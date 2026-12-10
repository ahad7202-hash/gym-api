import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fancy.dart';

/// Animated "how to do it" demos for gym exercises.
///
/// Each demo is a simple stick figure drawn with code (no pictures from the
/// internet), moving between key positions, plus the equipment and form tips.
/// Coordinates are in a 200 x 165 box (x 0..200, y -25..140); the floor is y = 135.

typedef Pose = Map<String, Offset>;
typedef Bone = (String from, String to, bool far);
typedef EquipmentPainter = void Function(Canvas c, Pose p, double t, Paint line, Paint fill);

class DemoFrame {
  final String label;
  final Pose pose;
  const DemoFrame(this.label, this.pose);
}

class ExerciseDemoData {
  final String title;
  final String muscles;
  final List<String> match; // words in the exercise name that select this demo
  final List<DemoFrame> frames;
  final List<Bone> bones;
  final List<String> tips;
  final Duration period; // one full cycle
  final double hold; // part of each step spent holding still (0..1)
  final bool feet; // draw feet (side view, standing)
  final EquipmentPainter? back;
  final EquipmentPainter? front;
  const ExerciseDemoData({
    required this.title,
    required this.muscles,
    required this.match,
    required this.frames,
    required this.bones,
    required this.tips,
    this.period = const Duration(milliseconds: 2800),
    this.hold = 0.25,
    this.feet = false,
    this.back,
    this.front,
  });
}

// ---------------------------------------------------------------- skeletons

const List<Bone> _side = [
  ('neck', 'hip', false),
  ('hip', 'knee', false),
  ('knee', 'foot', false),
  ('neck', 'elbow', false),
  ('elbow', 'hand', false),
];

const List<Bone> _sideRun = [
  ('hip', 'knee2', true),
  ('knee2', 'foot2', true),
  ('neck', 'elbow2', true),
  ('elbow2', 'hand2', true),
  ..._side,
];

const List<Bone> _front = [
  ('neck', 'hip', false),
  ('sL', 'sR', false),
  ('sL', 'eL', false),
  ('eL', 'hL', false),
  ('sR', 'eR', false),
  ('eR', 'hR', false),
  ('hip', 'kL', false),
  ('kL', 'fL', false),
  ('hip', 'kR', false),
  ('kR', 'fR', false),
];

Pose _p(Map<String, List<double>> m) => {for (final e in m.entries) e.key: Offset(e.value[0], e.value[1])};

// ---------------------------------------------------------------- equipment helpers

void _plate(Canvas c, Offset center, double r, Paint fill) {
  c.drawCircle(center, r, fill..color = const Color(0xFF475569));
  c.drawCircle(center, r * 0.55, fill..color = const Color(0xFF64748B));
  c.drawCircle(center, r * 0.18, fill..color = const Color(0xFFCBD5E1));
}

void _dumbbell(Canvas c, Offset h, Paint fill, {bool side = false}) {
  if (side) {
    c.drawCircle(h, 6, fill..color = const Color(0xFF475569));
    c.drawCircle(h, 2.2, fill..color = const Color(0xFFCBD5E1));
    return;
  }
  fill.color = const Color(0xFF475569);
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: h, width: 20, height: 3), const Radius.circular(1.5)), fill);
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: h.translate(-9, 0), width: 5, height: 11), const Radius.circular(1.5)), fill);
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: h.translate(9, 0), width: 5, height: 11), const Radius.circular(1.5)), fill);
}

void _bench(Canvas c, Rect top, List<double> legsX, Paint fill) {
  fill.color = const Color(0xFF94A3B8);
  for (final x in legsX) {
    c.drawRect(Rect.fromLTRB(x - 2, top.bottom, x + 2, 135), fill);
  }
  fill.color = Fancy.violet.withValues(alpha: 0.75);
  c.drawRRect(RRect.fromRectAndRadius(top, const Radius.circular(3)), fill);
}

// ---------------------------------------------------------------- the demos

final List<ExerciseDemoData> exerciseDemos = [
  // ---- Squat
  ExerciseDemoData(
    title: 'Squat',
    muscles: 'Thighs, glutes, core',
    match: ['squat'],
    bones: _side,
    feet: true,
    frames: [
      DemoFrame('Stand tall', _p({
        'head': [101, 15], 'neck': [100, 27], 'hip': [100, 72], 'knee': [102, 104], 'foot': [100, 135],
        'elbow': [114, 38], 'hand': [130, 40],
      })),
      DemoFrame('Sit back & down', _p({
        'head': [113, 51], 'neck': [108, 62], 'hip': [86, 104], 'knee': [122, 112], 'foot': [100, 135],
        'elbow': [126, 66], 'hand': [148, 66],
      })),
    ],
    tips: [
      'Feet shoulder-width apart, toes slightly out.',
      'Push your hips back as if sitting on a chair.',
      'Knees follow your toes - do not let them cave in.',
      'Keep chest up and back straight; heels stay on the floor.',
      'Push through your heels to stand up.',
    ],
  ),

  // ---- Leg press (before "press" so it is matched first)
  ExerciseDemoData(
    title: 'Leg Press',
    muscles: 'Thighs, glutes',
    match: ['leg press'],
    bones: _side,
    frames: [
      DemoFrame('Lower slowly', _p({
        'head': [38, 62], 'neck': [46, 74], 'hip': [72, 110], 'knee': [82, 78], 'foot': [104, 89],
        'elbow': [62, 96], 'hand': [74, 106],
      })),
      DemoFrame('Push away', _p({
        'head': [38, 62], 'neck': [46, 74], 'hip': [72, 110], 'knee': [98, 92], 'foot': [124, 76],
        'elbow': [62, 96], 'hand': [74, 106],
      })),
    ],
    back: (c, p, t, line, fill) {
      // rail, seat and back rest
      line
        ..color = const Color(0xFF94A3B8)
        ..strokeWidth = 4;
      c.drawLine(const Offset(84, 132), const Offset(178, 70), line);
      fill.color = Fancy.violet.withValues(alpha: 0.75);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(56, 116, 92, 123), const Radius.circular(3)), fill);
      line
        ..color = Fancy.violet.withValues(alpha: 0.75)
        ..strokeWidth = 7;
      c.drawLine(const Offset(30, 66), const Offset(60, 118), line);
      line.color = const Color(0xFF94A3B8);
      line.strokeWidth = 3;
      c.drawLine(const Offset(74, 123), const Offset(74, 135), line);
    },
    front: (c, p, t, line, fill) {
      // foot platform moves with the feet
      final f = p['foot']!;
      const perp = Offset(0.547, 0.837);
      line
        ..color = const Color(0xFF334155)
        ..strokeWidth = 5;
      final o = f.translate(4, -3);
      c.drawLine(o - perp * 18, o + perp * 18, line);
    },
    tips: [
      'Keep your back and head flat against the pad.',
      'Feet hip-width on the middle of the platform.',
      'Lower until knees are about 90 degrees.',
      'Push through your heels; never fully lock your knees.',
    ],
  ),

  // ---- Bench press
  ExerciseDemoData(
    title: 'Bench Press',
    muscles: 'Chest, shoulders, triceps',
    match: ['bench press', 'chest press'],
    bones: _side,
    frames: [
      DemoFrame('Press up', _p({
        'head': [154, 101], 'neck': [140, 103], 'hip': [80, 103], 'knee': [52, 104], 'foot': [42, 135],
        'elbow': [141, 82], 'hand': [142, 60],
      })),
      DemoFrame('Lower to chest', _p({
        'head': [154, 101], 'neck': [140, 103], 'hip': [80, 103], 'knee': [52, 104], 'foot': [42, 135],
        'elbow': [126, 111], 'hand': [138, 90],
      })),
    ],
    back: (c, p, t, line, fill) => _bench(c, const Rect.fromLTRB(60, 108, 162, 114), [72, 150], fill),
    front: (c, p, t, line, fill) => _plate(c, p['hand']!, 13, fill),
    tips: [
      'Lie flat, feet flat on the floor, eyes under the bar.',
      'Squeeze your shoulder blades together.',
      'Lower the bar slowly to the middle of your chest.',
      'Press straight up; keep wrists straight.',
    ],
  ),

  // ---- Push-ups
  ExerciseDemoData(
    title: 'Push-ups',
    muscles: 'Chest, shoulders, triceps, core',
    match: ['push-up', 'push up', 'pushup'],
    bones: _side,
    frames: [
      DemoFrame('Arms straight', _p({
        'head': [153, 87], 'neck': [140, 95], 'hip': [92, 113], 'knee': [65, 124], 'foot': [40, 133],
        'elbow': [140, 115], 'hand': [140, 134],
      })),
      DemoFrame('Chest to floor', _p({
        'head': [153, 113], 'neck': [140, 121], 'hip': [92, 127], 'knee': [65, 130], 'foot': [40, 133],
        'elbow': [122, 108], 'hand': [140, 134],
      })),
    ],
    tips: [
      'Hands under your shoulders, a bit wider than shoulder-width.',
      'Body in one straight line from head to heels.',
      'Lower your chest close to the floor, elbows at about 45 degrees.',
      'Do not let your hips sag or stick up.',
    ],
  ),

  // ---- Deadlift
  ExerciseDemoData(
    title: 'Deadlift',
    muscles: 'Back, glutes, hamstrings',
    match: ['deadlift', 'dead lift'],
    bones: _side,
    feet: true,
    frames: [
      DemoFrame('Hinge down', _p({
        'head': [127, 63], 'neck': [116, 70], 'hip': [78, 92], 'knee': [104, 112], 'foot': [100, 135],
        'elbow': [115, 95], 'hand': [114, 118],
      })),
      DemoFrame('Stand tall', _p({
        'head': [101, 15], 'neck': [100, 27], 'hip': [98, 72], 'knee': [100, 104], 'foot': [100, 135],
        'elbow': [101, 50], 'hand': [102, 74],
      })),
    ],
    front: (c, p, t, line, fill) => _plate(c, p['hand']!, 15, fill),
    tips: [
      'Bar over the middle of your feet, close to your shins.',
      'Keep your back flat - never round it.',
      'Push the floor away and drive your hips forward.',
      'Lower by pushing hips back; keep the bar close.',
    ],
  ),

  // ---- Lat pulldown
  ExerciseDemoData(
    title: 'Lat Pulldown',
    muscles: 'Back (lats), biceps',
    match: ['pulldown', 'pull-down', 'pull down', 'lat '],
    bones: _side,
    frames: [
      DemoFrame('Arms up', _p({
        'head': [95, 48], 'neck': [96, 60], 'hip': [100, 105], 'knee': [128, 105], 'foot': [130, 135],
        'elbow': [110, 40], 'hand': [115, 18],
      })),
      DemoFrame('Pull to chest', _p({
        'head': [95, 48], 'neck': [96, 60], 'hip': [100, 105], 'knee': [128, 105], 'foot': [130, 135],
        'elbow': [94, 80], 'hand': [110, 62],
      })),
    ],
    back: (c, p, t, line, fill) {
      fill.color = Fancy.violet.withValues(alpha: 0.75);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(82, 108, 118, 114), const Radius.circular(3)), fill);
      c.drawCircle(const Offset(128, 96), 6, fill);
      line
        ..color = const Color(0xFF94A3B8)
        ..strokeWidth = 3;
      c.drawLine(const Offset(100, 114), const Offset(100, 135), line);
      final h = p['hand']!;
      line.strokeWidth = 1.5;
      c.drawLine(Offset(h.dx, -25), h, line);
    },
    front: (c, p, t, line, fill) {
      final h = p['hand']!;
      line
        ..color = const Color(0xFF334155)
        ..strokeWidth = 4;
      c.drawLine(h.translate(-16, 0), h.translate(16, 0), line);
    },
    tips: [
      'Sit tall with thighs under the pad.',
      'Lean back slightly and pull the bar to your upper chest.',
      'Squeeze your shoulder blades down and together.',
      'Let the bar go up slowly - do not let it jerk your arms.',
    ],
  ),

  // ---- Shoulder press (front view)
  ExerciseDemoData(
    title: 'Shoulder Press',
    muscles: 'Shoulders, triceps',
    match: ['shoulder press', 'overhead press', 'military'],
    bones: _front,
    frames: [
      DemoFrame('At shoulders', _p({
        'head': [100, 10], 'neck': [100, 22], 'sL': [87, 26], 'sR': [113, 26], 'eL': [72, 36], 'eR': [128, 36],
        'hL': [74, 14], 'hR': [126, 14], 'hip': [100, 72], 'kL': [91, 104], 'kR': [109, 104], 'fL': [88, 135], 'fR': [112, 135],
      })),
      DemoFrame('Press overhead', _p({
        'head': [100, 10], 'neck': [100, 22], 'sL': [87, 26], 'sR': [113, 26], 'eL': [80, 4], 'eR': [120, 4],
        'hL': [84, -18], 'hR': [116, -18], 'hip': [100, 72], 'kL': [91, 104], 'kR': [109, 104], 'fL': [88, 135], 'fR': [112, 135],
      })),
    ],
    front: (c, p, t, line, fill) {
      _dumbbell(c, p['hL']!, fill);
      _dumbbell(c, p['hR']!, fill);
    },
    tips: [
      'Start with dumbbells at shoulder height, palms forward.',
      'Brace your core - do not arch your lower back.',
      'Press straight up until arms are almost straight.',
      'Lower slowly back to ear level.',
    ],
  ),

  // ---- Lateral raise (front view)
  ExerciseDemoData(
    title: 'Lateral Raise',
    muscles: 'Shoulders (side)',
    match: ['lateral', 'side raise'],
    bones: _front,
    frames: [
      DemoFrame('Arms down', _p({
        'head': [100, 10], 'neck': [100, 22], 'sL': [87, 26], 'sR': [113, 26], 'eL': [84, 48], 'eR': [116, 48],
        'hL': [83, 70], 'hR': [117, 70], 'hip': [100, 72], 'kL': [91, 104], 'kR': [109, 104], 'fL': [88, 135], 'fR': [112, 135],
      })),
      DemoFrame('Raise to shoulders', _p({
        'head': [100, 10], 'neck': [100, 22], 'sL': [87, 26], 'sR': [113, 26], 'eL': [66, 26], 'eR': [134, 26],
        'hL': [46, 28], 'hR': [154, 28], 'hip': [100, 72], 'kL': [91, 104], 'kR': [109, 104], 'fL': [88, 135], 'fR': [112, 135],
      })),
    ],
    front: (c, p, t, line, fill) {
      _dumbbell(c, p['hL']!, fill);
      _dumbbell(c, p['hR']!, fill);
    },
    tips: [
      'Stand tall with a slight bend in the elbows.',
      'Raise your arms out to the sides up to shoulder height.',
      'Lead with your elbows, not your hands.',
      'Use a light weight and lower slowly.',
    ],
  ),

  // ---- Bicep curl
  ExerciseDemoData(
    title: 'Bicep Curl',
    muscles: 'Biceps',
    match: ['bicep', 'dumbbell curl', 'barbell curl', 'hammer curl'],
    bones: _side,
    feet: true,
    frames: [
      DemoFrame('Arm down', _p({
        'head': [101, 15], 'neck': [100, 27], 'hip': [100, 72], 'knee': [100, 104], 'foot': [100, 135],
        'elbow': [107, 51], 'hand': [110, 75],
      })),
      DemoFrame('Curl up', _p({
        'head': [101, 15], 'neck': [100, 27], 'hip': [100, 72], 'knee': [100, 104], 'foot': [100, 135],
        'elbow': [107, 51], 'hand': [119, 31],
      })),
    ],
    front: (c, p, t, line, fill) => _dumbbell(c, p['hand']!, fill, side: true),
    tips: [
      'Keep your elbows pinned to your sides.',
      'Do not swing your body - only the forearm moves.',
      'Squeeze the biceps at the top.',
      'Lower slowly all the way down.',
    ],
  ),

  // ---- Tricep dips (on a bench)
  ExerciseDemoData(
    title: 'Tricep Dips',
    muscles: 'Triceps, chest, shoulders',
    match: ['dip'],
    bones: _side,
    frames: [
      DemoFrame('Arms straight', _p({
        'head': [88, 46], 'neck': [86, 58], 'hip': [94, 100], 'knee': [126, 100], 'foot': [140, 135],
        'elbow': [84, 80], 'hand': [82, 100],
      })),
      DemoFrame('Lower down', _p({
        'head': [94, 66], 'neck': [92, 78], 'hip': [98, 122], 'knee': [128, 108], 'foot': [140, 135],
        'elbow': [70, 84], 'hand': [82, 100],
      })),
    ],
    back: (c, p, t, line, fill) => _bench(c, const Rect.fromLTRB(36, 100, 86, 106), [44, 78], fill),
    tips: [
      'Hands on the bench edge, fingers forward.',
      'Keep your back close to the bench.',
      'Bend elbows straight back to about 90 degrees.',
      'Push up through your palms until arms are straight.',
    ],
  ),

  // ---- Plank
  ExerciseDemoData(
    title: 'Plank',
    muscles: 'Core, shoulders',
    match: ['plank'],
    bones: _side,
    period: const Duration(milliseconds: 3200),
    hold: 0.4,
    frames: [
      DemoFrame('Hold', _p({
        'head': [151, 106], 'neck': [138, 113], 'hip': [90, 123], 'knee': [64, 128], 'foot': [40, 133],
        'elbow': [138, 134], 'hand': [160, 134],
      })),
      DemoFrame('Keep breathing', _p({
        'head': [151, 105], 'neck': [138, 112], 'hip': [90, 121], 'knee': [64, 127], 'foot': [40, 133],
        'elbow': [138, 134], 'hand': [160, 134],
      })),
    ],
    back: (c, p, t, line, fill) {
      // dotted guide line: body should be straight
      line
        ..color = Fancy.green.withValues(alpha: 0.7)
        ..strokeWidth = 1.5;
      for (var x = 34.0; x < 150; x += 8) {
        final y = 134 - (x - 34) * 0.204;
        c.drawLine(Offset(x, y - 10), Offset(x + 4, y - 10.8), line);
      }
    },
    tips: [
      'Elbows under your shoulders, forearms on the floor.',
      'Body straight from head to heels (follow the green line).',
      'Squeeze your stomach and glutes.',
      'Do not let your hips drop; breathe normally.',
    ],
  ),

  // ---- Treadmill / running
  ExerciseDemoData(
    title: 'Treadmill Run',
    muscles: 'Heart & lungs, legs',
    match: ['treadmill', ' run', 'jog'],
    bones: _sideRun,
    period: const Duration(milliseconds: 900),
    hold: 0.05,
    frames: [
      DemoFrame('Run', _p({
        'head': [108, 19], 'neck': [105, 31], 'hip': [100, 76],
        'knee': [116, 96], 'foot': [108, 124], 'knee2': [90, 102], 'foot2': [74, 116],
        'elbow': [114, 52], 'hand': [124, 44], 'elbow2': [94, 52], 'hand2': [88, 66],
      })),
      DemoFrame('Run', _p({
        'head': [108, 17], 'neck': [105, 29], 'hip': [100, 74],
        'knee': [90, 100], 'foot': [74, 114], 'knee2': [116, 94], 'foot2': [108, 124],
        'elbow': [94, 52], 'hand': [88, 66], 'elbow2': [114, 52], 'hand2': [124, 44],
      })),
    ],
    back: (c, p, t, line, fill) {
      fill.color = const Color(0xFF334155);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(30, 126, 172, 134), const Radius.circular(4)), fill);
      // moving belt stripes
      line
        ..color = const Color(0xFF94A3B8)
        ..strokeWidth = 2;
      final shift = (t * 4 % 1) * 16;
      for (var x = 34.0 - shift; x < 168; x += 16) {
        if (x > 32) c.drawLine(Offset(x, 130), Offset(x + 6, 130), line);
      }
      line
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 4;
      c.drawLine(const Offset(166, 126), const Offset(176, 58), line);
      c.drawLine(const Offset(176, 58), const Offset(150, 60), line);
      fill.color = Fancy.violet.withValues(alpha: 0.8);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(166, 46, 188, 58), const Radius.circular(3)), fill);
    },
    tips: [
      'Start slow to warm up, then raise the speed.',
      'Stand tall, look forward, relax your shoulders.',
      'Land softly under your body, not far in front.',
      'Do not hold the handrails while running.',
    ],
  ),
];

/// The demo for an exercise name, or null when there is none yet.
ExerciseDemoData? findExerciseDemo(String? name) {
  final n = ' ${(name ?? '').toLowerCase()} ';
  for (final d in exerciseDemos) {
    if (d.match.any(n.contains)) return d;
  }
  return null;
}

// ---------------------------------------------------------------- widget

/// Looping animated demo. Shows a friendly placeholder for unknown exercises.
class ExerciseDemo extends StatefulWidget {
  final String? name;
  final double height;
  final bool showLabel;
  const ExerciseDemo({super.key, required this.name, this.height = 160, this.showLabel = true});

  @override
  State<ExerciseDemo> createState() => _ExerciseDemoState();
}

class _ExerciseDemoState extends State<ExerciseDemo> with SingleTickerProviderStateMixin {
  late ExerciseDemoData? _demo = findExerciseDemo(widget.name);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _demo?.period ?? const Duration(seconds: 2),
  )..repeat();

  @override
  void didUpdateWidget(covariant ExerciseDemo old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) {
      _demo = findExerciseDemo(widget.name);
      _c.duration = _demo?.period ?? const Duration(seconds: 2);
      _c
        ..reset()
        ..repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final demo = _demo;
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF1ECFF), Color(0xFFFFEFF4)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: demo == null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.fitness_center, size: widget.height * 0.3, color: Fancy.violet.withValues(alpha: 0.5)),
                const SizedBox(height: 6),
                Text('No animation for this exercise yet.\nAsk your trainer to show you the form.',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
              ]),
            )
          : AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final (pose, label) = _poseAt(demo, _c.value);
                return Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _DemoPainter(demo, pose, _c.value))),
                  if (widget.showLabel)
                    Positioned(
                      left: 10,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(10)),
                        child: Text(label.toUpperCase(),
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Fancy.pink, letterSpacing: 1)),
                      ),
                    ),
                ]);
              },
            ),
    );
  }

  /// Pose at time t (0..1): hold each key position, then move smoothly to the next.
  (Pose, String) _poseAt(ExerciseDemoData d, double t) {
    final n = d.frames.length;
    final x = t * n;
    final i = x.floor() % n;
    final u = x - x.floor();
    final a = d.frames[i], b = d.frames[(i + 1) % n];
    if (u < d.hold) return (a.pose, a.label);
    final k = Curves.easeInOut.transform(((u - d.hold) / (1 - d.hold)).clamp(0.0, 1.0));
    final pose = <String, Offset>{
      for (final key in a.pose.keys) key: Offset.lerp(a.pose[key], b.pose[key] ?? a.pose[key], k)!,
    };
    return (pose, k < 0.5 ? a.label : b.label);
  }
}

class _DemoPainter extends CustomPainter {
  final ExerciseDemoData demo;
  final Pose pose;
  final double t;
  _DemoPainter(this.demo, this.pose, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    const boxW = 200.0, boxTop = -25.0, boxH = 165.0;
    final s = math.min(size.width / boxW, size.height / boxH) * 0.95;
    canvas.save();
    canvas.translate((size.width - boxW * s) / 2, (size.height - boxH * s) / 2);
    canvas.scale(s);
    canvas.translate(0, -boxTop);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..style = PaintingStyle.fill;

    // floor
    line
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 2;
    canvas.drawLine(const Offset(8, 135.5), const Offset(192, 135.5), line);

    demo.back?.call(canvas, pose, t, line, fill);

    // body
    final body = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 7;
    for (final (from, to, far) in demo.bones) {
      final a = pose[from], b = pose[to];
      if (a == null || b == null) continue;
      body.color = far ? Fancy.navy.withValues(alpha: 0.30) : Fancy.navy;
      canvas.drawLine(a, b, body);
    }
    if (demo.feet) {
      body.color = Fancy.navy;
      body.strokeWidth = 5;
      for (final f in ['foot', 'foot2']) {
        final p = pose[f];
        if (p != null) canvas.drawLine(p.translate(-2, 0), p.translate(10, 0), body);
      }
    }
    final head = pose['head'];
    if (head != null) {
      canvas.drawCircle(head, 9, fill..color = Fancy.navy);
      canvas.drawCircle(head.translate(3, -2), 2.2, fill..color = Colors.white.withValues(alpha: 0.25));
    }

    demo.front?.call(canvas, pose, t, line, fill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DemoPainter old) => true;
}

// ---------------------------------------------------------------- guide sheet

/// Bottom sheet: big animation, muscles, form tips and the trainer's notes.
Future<void> showExerciseGuide(BuildContext context, Map exercise) {
  final name = '${exercise['exercise_name'] ?? exercise['name'] ?? 'Exercise'}';
  final demo = findExerciseDemo(name);
  final notes = [
    if ('${exercise['instructions'] ?? ''}'.trim().isNotEmpty) '${exercise['instructions']}',
    if ('${exercise['notes'] ?? ''}'.trim().isNotEmpty) '${exercise['notes']}',
  ];
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (c, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
        Text(name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Fancy.navy)),
        const SizedBox(height: 2),
        Text(demo?.muscles ?? '${exercise['muscle_group'] ?? ''}', style: TextStyle(color: Colors.grey.shade600)),
        const SizedBox(height: 14),
        ExerciseDemo(name: name, height: 240),
        if (exercise['sets'] != null) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip(Icons.repeat, '${exercise['sets']} sets'),
            _chip(Icons.tag, '${exercise['reps']}'),
            if (exercise['rest_seconds'] != null) _chip(Icons.hourglass_bottom, 'rest ${exercise['rest_seconds']}s'),
          ]),
        ],
        const SizedBox(height: 18),
        if (demo != null) ...[
          const Text('HOW TO DO IT RIGHT',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2, fontSize: 13, color: Fancy.violet)),
          const SizedBox(height: 8),
          for (var i = 0; i < demo.tips.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(gradient: Fancy.hotGradient, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(demo.tips[i], style: const TextStyle(fontSize: 15, height: 1.35))),
              ]),
            ),
        ],
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Fancy.orange.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.sports, color: Fancy.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('From your trainer', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final n in notes) Padding(padding: const EdgeInsets.only(top: 4), child: Text(n)),
                ]),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.health_and_safety_outlined, size: 18, color: Colors.grey.shade600),
          const SizedBox(width: 6),
          Expanded(
            child: Text('Stop if you feel pain. Ask your trainer to check your form.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ),
        ]),
      ]),
    ),
  );
}

Widget _chip(IconData icon, String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Fancy.violet.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: Fancy.violet),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(color: Fancy.violet, fontWeight: FontWeight.w600, fontSize: 12)),
      ]),
    );
