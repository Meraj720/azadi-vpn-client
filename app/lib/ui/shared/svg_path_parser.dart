import 'dart:ui';

/// Parses standard SVG `d` path strings (`M/m`, `L/l`, `H/h`, `V/v`, `C/c`,
/// `Q/q`, `A/a`, `Z/z`, including compact flag notation) into Flutter [Path]s.
Path parseSvgPathData(String data, {PathFillType fillType = PathFillType.nonZero}) {
  final path = Path()..fillType = fillType;
  final reader = _SvgPathReader(data);

  var current = Offset.zero;
  var subpathStart = Offset.zero;
  var command = '';

  while (!reader.isDone) {
    final nextCmd = reader.tryReadCommand();
    if (nextCmd != null) {
      command = nextCmd;
    } else if (command.isEmpty) {
      break;
    }

    switch (command) {
      case 'M':
      case 'm':
        final isRel = command == 'm';
        final x = reader.readNumber();
        final y = reader.readNumber();
        current = isRel ? current + Offset(x, y) : Offset(x, y);
        subpathStart = current;
        path.moveTo(current.dx, current.dy);
        // Subsequent coordinate pairs after M/m are treated as implicit L/l.
        command = isRel ? 'l' : 'L';
      case 'L':
      case 'l':
        final isRel = command == 'l';
        final x = reader.readNumber();
        final y = reader.readNumber();
        current = isRel ? current + Offset(x, y) : Offset(x, y);
        path.lineTo(current.dx, current.dy);
      case 'H':
      case 'h':
        final isRel = command == 'h';
        final x = reader.readNumber();
        current = Offset(isRel ? current.dx + x : x, current.dy);
        path.lineTo(current.dx, current.dy);
      case 'V':
      case 'v':
        final isRel = command == 'v';
        final y = reader.readNumber();
        current = Offset(current.dx, isRel ? current.dy + y : y);
        path.lineTo(current.dx, current.dy);
      case 'C':
      case 'c':
        final isRel = command == 'c';
        final x1 = reader.readNumber();
        final y1 = reader.readNumber();
        final x2 = reader.readNumber();
        final y2 = reader.readNumber();
        final x = reader.readNumber();
        final y = reader.readNumber();
        final p1 = isRel ? current + Offset(x1, y1) : Offset(x1, y1);
        final p2 = isRel ? current + Offset(x2, y2) : Offset(x2, y2);
        final p = isRel ? current + Offset(x, y) : Offset(x, y);
        path.cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, p.dx, p.dy);
        current = p;
      case 'Q':
      case 'q':
        final isRel = command == 'q';
        final x1 = reader.readNumber();
        final y1 = reader.readNumber();
        final x = reader.readNumber();
        final y = reader.readNumber();
        final p1 = isRel ? current + Offset(x1, y1) : Offset(x1, y1);
        final p = isRel ? current + Offset(x, y) : Offset(x, y);
        path.quadraticBezierTo(p1.dx, p1.dy, p.dx, p.dy);
        current = p;
      case 'A':
      case 'a':
        final isRel = command == 'a';
        final rx = reader.readNumber();
        final ry = reader.readNumber();
        final rotation = reader.readNumber();
        final largeArc = reader.readFlag();
        final sweep = reader.readFlag();
        final x = reader.readNumber();
        final y = reader.readNumber();
        final p = isRel ? current + Offset(x, y) : Offset(x, y);
        path.arcToPoint(
          p,
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: largeArc,
          clockwise: sweep,
        );
        current = p;
      case 'Z':
      case 'z':
        path.close();
        current = subpathStart;
        command = '';
      default:
        throw FormatException('Unsupported SVG path command "$command" in "$data"');
    }
  }

  return path;
}

class _SvgPathReader {
  _SvgPathReader(this.source);

  final String source;
  int _index = 0;

  bool get isDone {
    _skipSeparators();
    return _index >= source.length;
  }

  void _skipSeparators() {
    while (_index < source.length) {
      final code = source.codeUnitAt(_index);
      if (code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x2C) {
        _index++;
      } else {
        break;
      }
    }
  }

  bool _isCommandChar(int code) {
    return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
  }

  String? tryReadCommand() {
    _skipSeparators();
    if (_index >= source.length) return null;
    final code = source.codeUnitAt(_index);
    if (_isCommandChar(code) && code != 0x65 && code != 0x45) {
      _index++;
      return String.fromCharCode(code);
    }
    return null;
  }

  bool readFlag() {
    _skipSeparators();
    if (_index >= source.length) {
      throw FormatException('Unexpected end of SVG path while reading flag');
    }
    final ch = source[_index++];
    if (ch == '1') return true;
    if (ch == '0') return false;
    throw FormatException('Expected SVG arc flag 0 or 1, got "$ch"');
  }

  double readNumber() {
    _skipSeparators();
    final start = _index;
    if (_index < source.length &&
        (source[_index] == '+' || source[_index] == '-')) {
      _index++;
    }
    var seenDot = false;
    var seenExponent = false;
    while (_index < source.length) {
      final c = source[_index];
      if (c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39) {
        _index++;
      } else if (c == '.' && !seenDot && !seenExponent) {
        seenDot = true;
        _index++;
      } else if ((c == 'e' || c == 'E') && !seenExponent) {
        seenExponent = true;
        _index++;
        if (_index < source.length &&
            (source[_index] == '+' || source[_index] == '-')) {
          _index++;
        }
      } else {
        break;
      }
    }
    if (_index == start) {
      throw FormatException('Expected SVG number at offset $start in "$source"');
    }
    return double.parse(source.substring(start, _index));
  }
}
