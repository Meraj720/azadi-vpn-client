import 'dart:ui';

import 'svg_path_parser.dart';

/// Shared verbatim vector geometry for Azadi Tower (`512x512` squircle viewBox)
/// and the official `AZADI •))) VPN` wordmark (`-4 72 612 96` viewBox).
///
/// Extracted identically from `assets/icons/azadi-vpn-icon.svg`,
/// `assets/azadi-connect-button-studio.html`, and `assets/azadi-splash-studio.html`
/// so both the 4-state Squircle Connect button and the 1.7s Portal Awakening
/// Splash Screen animate the exact locked vector shapes without duplication.
abstract final class AzadiTowerVector {
  static final RRect outerSquircle = RRect.fromRectAndRadius(
    const Rect.fromLTWH(0, 0, 512, 512),
    const Radius.circular(112),
  );

  static final RRect baseRimRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(2.5, 2.5, 507, 507),
    const Radius.circular(109.5),
  );

  static final RRect borderTrackRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(3.5, 3.5, 505, 505),
    const Radius.circular(108.5),
  );

  static final Path borderTrackPath = Path()..addRRect(borderTrackRRect);

  static final Path tunnelClip = parseSvgPathData(
    'M174,408c6-82,38-124,82-132,44,8,76,50,82,132h-164Z',
  );

  static final Path vaultClip = parseSvgPathData(
    'M158,408c22-94,56-180,98-222,42,42,76,128,98,222h-16c-6-82-38-124-82-132-44,8-76,50-82,132h-16Z',
  );

  static final Path frontBody = parseSvgPathData(
    'M439.92,408h-85.92c-22-94-56-180-98-222-42,42-76,128-98,222h-85.92c-4.14,0-6.48-4.74-3.98-8.03,41.87-55.06,79.13-103.85,106.27-145,31.46-47.7,42.19-106.11,29.95-161.92-.08-.37-.16-.73-.24-1.1-1.34-6.1,4.52-11.32,10.42-9.28h.04c21.15,7.31,61.81,7.31,82.96,0h0c5.91-2.04,11.77,3.17,10.42,9.28-.08.37-.16.73-.24,1.1-12.24,55.81-1.51,114.22,29.95,161.92,27.14,41.15,64.41,89.94,106.27,145,2.5,3.29.16,8.03-3.98,8.03Z',
  );

  // Six tunnel depth layers (Step 1 = mouth -> Step 6 = luminous core).
  static final List<Path> tunnelSteps = <Path>[
    Path()..addRect(const Rect.fromLTWH(170, 274, 172, 136)),
    parseSvgPathData('M189,402c5-67,31-101,67-108,36,7,62,41,67,108h-134Z'),
    parseSvgPathData(
      'M203.5,396.5c3.9-52.5,24.3-79.4,52.5-84.5,28.2,5.1,48.6,32,52.5,84.5h-105Z',
    ),
    parseSvgPathData(
      'M217.5,391c2.8-38.5,17.8-58.2,38.5-62,20.7,3.8,35.7,23.5,38.5,62h-77Z',
    ),
    parseSvgPathData(
      'M230.6,386c1.8-25.5,11.8-38.5,25.4-41,13.6,2.5,23.6,15.5,25.4,41h-50.8Z',
    ),
    parseSvgPathData(
      'M242.1,381.5c1-14,6.4-21.1,13.9-22.5,7.5,1.4,12.9,8.5,13.9,22.5h-27.8Z',
    ),
  ];

  static final Path tunnelFloor = parseSvgPathData(
    'M174,408l68.1-26.5h27.8l68.1,26.5h-164Z',
  );

  static const Offset railLeftStart = Offset(174, 408);
  static const Offset railLeftEnd = Offset(242.1, 381.5);
  static const Offset railRightStart = Offset(338, 408);
  static const Offset railRightEnd = Offset(269.9, 381.5);

  static final RRect horizonRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(116, 417, 280, 3),
    const Radius.circular(1.5),
  );

  static final Path leftWingBody = parseSvgPathData(
    'M209,83l-3.47,4.68c-6.15,8.28-15.26,13.86-25.43,15.58h0c-12.76,2.16-22.1,13.22-22.1,26.16v154.58l30-28,36-80,3-87-18-6Z',
  );

  static final Path rightWingBody = parseSvgPathData(
    'M303,83l3.47,4.68c6.15,8.28,15.26,13.86,25.43,15.58h0c12.76,2.16,22.1,13.22,22.1,26.16v154.58l-30-28-36-80-3-87,18-6Z',
  );

  static final List<RRect> wingAccents = <RRect>[
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(171, 116.5, 6, 22),
      const Radius.circular(3),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(187, 112, 6, 22),
      const Radius.circular(3),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(172.5, 144.5, 3, 145),
      const Radius.circular(1.5),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(188.5, 140, 3, 149.5),
      const Radius.circular(1.5),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(335, 116.5, 6, 22),
      const Radius.circular(3),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(319, 112, 6, 22),
      const Radius.circular(3),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(336.5, 144.5, 3, 145),
      const Radius.circular(1.5),
    ),
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(320.5, 140, 3, 149.5),
      const Radius.circular(1.5),
    ),
  ];

  // Bottom-to-top vertical climb segments on the side wings.
  static final List<Path> wingPulsePaths = <Path>[
    parseSvgPathData('M174,288 L174,145'),
    parseSvgPathData('M190,288 L190,141'),
    parseSvgPathData('M338,288 L338,145'),
    parseSvgPathData('M322,288 L322,141'),
  ];

  static final List<Path> vaultRibs = <Path>[
    parseSvgPathData('M246,195 Q257,205 268,220'),
    parseSvgPathData('M233,210 Q255,228 282,260'),
    parseSvgPathData('M215,232 Q250,258 296,300'),
    parseSvgPathData('M196,264 Q242,294 314,346'),
    parseSvgPathData('M266,195 Q255,205 244,220'),
    parseSvgPathData('M279,210 Q257,228 230,260'),
    parseSvgPathData('M297,232 Q262,258 216,300'),
    parseSvgPathData('M316,264 Q270,294 198,346'),
  ];

  // 5 crown windows ordered left-to-right (center window = index 2).
  static final List<Path> crownWindows = <Path>[
    parseSvgPathData(
      'M221.27,95.03h.47c2.91,0,5.27,2.36,5.27,5.27v16.73h-11v-16.73c0-2.91,2.36-5.27,5.27-5.27Z',
    ),
    parseSvgPathData(
      'M238.52,97.03h.47c2.91,0,5.27,2.36,5.27,5.27v16.73h-11v-16.73c0-2.91,2.36-5.27,5.27-5.27Z',
    ),
    parseSvgPathData(
      'M255.77,98.03h.47c2.91,0,5.27,2.36,5.27,5.27v16.73h-11v-16.73c0-2.91,2.36-5.27,5.27-5.27Z',
    ),
    parseSvgPathData(
      'M273.02,97.03h.47c2.91,0,5.27,2.36,5.27,5.27v16.73h-11v-16.73c0-2.91,2.36-5.27,5.27-5.27Z',
    ),
    parseSvgPathData(
      'M290.27,95.03h.47c2.91,0,5.27,2.36,5.27,5.27v16.73h-11v-16.73c0-2.91,2.36-5.27,5.27-5.27Z',
    ),
  ];

  // 4 curved leg ribs ordered bottom-to-top for directional climb animations.
  static final List<Path> legRibPaths = <Path>[
    parseSvgPathData('M98,408 C146,318 196,236 224,193'),
    parseSvgPathData('M128,408 C159,322 199,244 235,196'),
    parseSvgPathData('M414,408 C366,318 316,236 288,193'),
    parseSvgPathData('M384,408 C353,322 313,244 277,196'),
  ];

  static final Expando<List<PathMetric>> _metricsCache =
      Expando<List<PathMetric>>('AzadiPathMetrics');

  /// Returns cached [PathMetric] snapshots for a static [Path], computing them
  /// at most once per [Path] instance so `paint()` never re-tessellates curves.
  static List<PathMetric> metricsFor(Path path) {
    final existing = _metricsCache[path];
    if (existing != null) return existing;
    final computed = path.computeMetrics().toList(growable: false);
    _metricsCache[path] = computed;
    return computed;
  }

  /// Eagerly initializes all static tower/wordmark paths and metric caches
  /// before the first splash frame renders.
  static void precomputeMetrics() {
    metricsFor(borderTrackPath);
    frontBody;
    tunnelClip;
    vaultClip;
    tunnelFloor;
    tunnelSteps;
    leftWingBody;
    rightWingBody;
    wingPulsePaths;
    vaultRibs;
    crownWindows;
    for (final rib in legRibPaths) {
      metricsFor(rib);
    }
    AzadiWordmarkVector.a1Body;
    AzadiWordmarkVector.a2Body;
    AzadiWordmarkVector.aArches;
    AzadiWordmarkVector.aDiamonds;
    AzadiWordmarkVector.letterZ;
    AzadiWordmarkVector.letterD;
    AzadiWordmarkVector.letterIBody;
    AzadiWordmarkVector.letterIKey;
    for (final wave in AzadiWordmarkVector.signalWaves) {
      metricsFor(wave);
    }
    AzadiWordmarkVector.letterV;
    AzadiWordmarkVector.letterP;
    AzadiWordmarkVector.letterN;
  }
}

/// Shared verbatim paths for the `AZADI •))) VPN` wordmark (`-4 72 612 96`).
abstract final class AzadiWordmarkVector {
  static final Path _letterA = parseSvgPathData(
    'M 30.8 75.8 Q 44 78.2, 57.2 75.8 Q 60.2 75.2, 59.8 78.2 C 59.2 84, 58.6 89, 59 95 C 60 118, 69.5 140.5, 86.2 158.2 C 87.8 159.9, 86.7 162, 84.4 162 L 67.5 162 Q 65.8 162, 65.5 160.3 C 62.5 141, 54.8 127.8, 44 124 C 33.2 127.8, 25.5 141, 22.5 160.3 Q 22.2 162, 20.5 162 L 3.6 162 C 1.3 162, 0.2 159.9, 1.8 158.2 C 18.5 140.5, 28 118, 29 95 C 29.4 89, 28.8 84, 28.2 78.2 Q 27.8 75.2, 30.8 75.8 Z',
  );
  static final Path _aArch1 = parseSvgPathData(
    'M 34.2 88 L 34.2 82.8 A 1.8 1.8 0 0 1 37.8 82.8 L 37.8 88 Z',
  );
  static final Path _aArch2 = parseSvgPathData(
    'M 42.2 88.6 L 42.2 83.4 A 1.8 1.8 0 0 1 45.8 83.4 L 45.8 88.6 Z',
  );
  static final Path _aArch3 = parseSvgPathData(
    'M 50.2 88 L 50.2 82.8 A 1.8 1.8 0 0 1 53.8 82.8 L 53.8 88 Z',
  );
  static final Path _aDiamond = parseSvgPathData(
    'M 44 93 C 50 99.5, 50 107.5, 44 114 C 38 107.5, 38 99.5, 44 93 Z',
  );

  static final Path a1Body = _letterA;
  static final Path a2Body = _letterA.shift(const Offset(168, 0));

  static final List<Path> aArches = <Path>[
    _aArch1,
    _aArch2,
    _aArch3,
    _aArch1.shift(const Offset(168, 0)),
    _aArch2.shift(const Offset(168, 0)),
    _aArch3.shift(const Offset(168, 0)),
  ];

  static final List<Path> aDiamonds = <Path>[
    _aDiamond,
    _aDiamond.shift(const Offset(168, 0)),
  ];

  static final Path letterZ = parseSvgPathData(
    'M 5.2 78 L 65.8 78 Q 68 78, 68 80.2 L 68 85.2 Q 68 86.8, 67 88.2 C 60.5 98, 28 139.5, 22 151 L 65.8 151 Q 68 151, 67.4 153.2 L 65.6 159.8 Q 65 162, 62.8 162 L 2.2 162 Q 0 162, 0 159.8 L 0 154.8 Q 0 153.2, 1 151.8 C 7.5 142, 40 100.5, 46 89 L 2.2 89 Q 0 89, 0.6 86.8 L 2.4 80.2 Q 3 78, 5.2 78 Z',
  ).shift(const Offset(94, 0));

  static final Path letterD = parseSvgPathData(
    'M 2.2 78 L 34 78 C 59 78, 72 93, 72 120 C 72 147, 59 162, 34 162 L 2.2 162 Q 0 162, 0.1 159.8 C 1.5 133, 1.5 107, 0.1 80.2 Q 0 78, 2.2 78 Z '
    'M 16.5 89 L 34 89 C 50 89, 56.5 100, 56.5 120 C 56.5 140, 50 151, 34 151 L 16.5 151 Q 15 151, 15.1 149.5 C 16.5 130, 16.5 110, 15.1 90.5 Q 15 89, 16.5 89 Z',
    fillType: PathFillType.evenOdd,
  ).shift(const Offset(265, 0));

  static final Path letterIBody = parseSvgPathData(
    'M 7.02 103 A 14 14 0 1 1 22.98 103 C 24.1 122, 25.4 141, 26.8 159.5 Q 27 162, 24.5 162 L 5.5 162 Q 3 162, 3.2 159.5 C 4.6 141, 5.9 122, 7.02 103 Z',
  ).shift(const Offset(349, 0));

  static final Path letterIKey = parseSvgPathData(
    'M 12.96 96.5 A 5.4 5.4 0 1 1 17.04 96.5 C 17.6 113, 18.7 131, 19.6 148 Q 19.7 150, 17.7 150 L 12.3 150 Q 10.3 150, 10.4 148 C 11.3 131, 12.4 113, 12.96 96.5 Z',
  ).shift(const Offset(349, 0));

  static final List<Path> signalWaves = <Path>[
    parseSvgPathData('M 381.57 80.94 A 20.5 20.5 0 0 1 381.57 102.06'),
    parseSvgPathData('M 388.17 76.40 A 28.5 28.5 0 0 1 388.17 106.60'),
    parseSvgPathData('M 396.52 74.93 A 36.5 36.5 0 0 1 396.52 108.07'),
  ];

  static final Path letterV = parseSvgPathData(
    'M 2.2 78 L 9.5 78 Q 11.3 78, 11.7 79.8 C 16.7 103, 23 125.5, 29 144 C 35 125.5, 41.3 103, 46.3 79.8 Q 46.7 78, 48.5 78 L 55.8 78 Q 58 78, 57.5 80.2 C 50.6 111, 41.8 138.5, 35.4 162 Q 34.8 164, 32.6 164 L 25.4 164 Q 23.2 164, 22.6 162 C 16.2 138.5, 7.4 111, 0.5 80.2 Q 0 78, 2.2 78 Z',
  ).shift(const Offset(419, 0));

  static final Path letterP = parseSvgPathData(
    'M 2.2 78 L 27 78 C 43 78, 50 86, 50 101 C 50 116, 43 124, 27 124 L 12.2 124 Q 10.7 124, 10.6 125.5 C 10.2 138, 10.2 149, 10 159.8 Q 9.9 162, 7.8 162 L 2.2 162 Q 0 162, 0.1 159.8 C 1.2 133, 1.2 107, 0.1 80.2 Q 0 78, 2.2 78 Z '
    'M 12 86.5 L 26 86.5 C 35.5 86.5, 39.5 91, 39.5 101 C 39.5 111, 35.5 115.5, 26 115.5 L 12 115.5 Q 10.5 115.5, 10.6 114 C 11.2 105.5, 11.2 96.5, 10.6 88 Q 10.5 86.5, 12 86.5 Z',
    fillType: PathFillType.evenOdd,
  ).shift(const Offset(487, 0));

  static final Path letterN = parseSvgPathData(
    'M 2.2 78 L 8.5 78 Q 10.2 78, 11 79.5 L 44 140.5 L 44 80.2 Q 44 78, 46.2 78 L 51.8 78 Q 54 78, 53.9 80.2 C 53 107, 53 133, 53.9 159.8 Q 54 162, 51.8 162 L 45.5 162 Q 43.8 162, 43 160.5 L 10 99.5 L 10 159.8 Q 10 162, 7.8 162 L 2.2 162 Q 0 162, 0.1 159.8 C 1 133, 1 107, 0.1 80.2 Q 0 78, 2.2 78 Z',
  ).shift(const Offset(548, 0));
}
