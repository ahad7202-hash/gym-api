import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api.dart';
import '../../utils.dart';
import '../../widgets/exercise_demo.dart';
import '../../widgets/fancy.dart';

/// Reads a time from the trainer's "reps" text, e.g. "45s", "30 sec", "1 min", "1:30", "10 minutes".
/// Returns seconds, or null when it is a normal rep count like "12" or "8-10".
int? exerciseSeconds(dynamic reps) {
  final text = '${reps ?? ''}'.trim().toLowerCase();
  final clock = RegExp(r'^(\d+):(\d{2})$').firstMatch(text);
  if (clock != null) return int.parse(clock.group(1)!) * 60 + int.parse(clock.group(2)!);
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\b').firstMatch(text);
  if (m == null) return null;
  final n = double.parse(m.group(1)!);
  final unit = m.group(2)!;
  if (unit.startsWith('h')) return (n * 3600).round();
  if (unit.startsWith('m')) return (n * 60).round();
  return n.round();
}

String clockText(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

enum _Phase { work, rest }

/// Guided workout: session stopwatch, set counter, rest countdown between sets,
/// and a countdown for timed exercises. Saves the session when finished.
/// Returns true when a session was saved.
class WorkoutSessionScreen extends StatefulWidget {
  final String title;
  final int? planId;
  final int day;
  final List exercises;
  const WorkoutSessionScreen({super.key, required this.title, required this.planId, required this.day, required this.exercises});

  @override
  State<WorkoutSessionScreen> createState() => _WorkoutSessionScreenState();
}

class _WorkoutSessionScreenState extends State<WorkoutSessionScreen> {
  late final List<Map> _ex = [for (final e in widget.exercises) Map.from(e as Map)];
  late final List<int> _done = List.filled(_ex.length, 0); // sets done per exercise

  // Session stopwatch (pausable).
  final DateTime _start = DateTime.now();
  Duration _pausedTotal = Duration.zero;
  DateTime? _pausedAt;

  int _i = 0; // current exercise
  _Phase _phase = _Phase.work;

  // Countdown (timed exercise or rest).
  DateTime? _cdEnd;
  int _cdTotal = 0;
  int? _cdLeftWhenPaused;
  int _lastBeep = -1;
  bool _cdWasRunning = false; // countdown running when the whole workout was paused

  Timer? _ticker;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  // ---------- helpers ----------
  Map get _cur => _ex[_i];
  int _sets(int i) => toNum(_ex[i]['sets']).toInt().clamp(1, 50);
  int _rest(int i) => toNum(_ex[i]['rest_seconds']).toInt().clamp(0, 900);
  int? get _timed => exerciseSeconds(_cur['reps']);
  bool _complete(int i) => _done[i] >= _sets(i);
  bool get _allComplete => List.generate(_ex.length, _complete).every((c) => c);
  int get _setsDoneTotal => _done.fold(0, (a, b) => a + b);
  int get _setsTotal => List.generate(_ex.length, _sets).fold(0, (a, b) => a + b);
  bool get _paused => _pausedAt != null;

  int get _elapsed {
    final now = _pausedAt ?? DateTime.now();
    return (now.difference(_start) - _pausedTotal).inSeconds;
  }

  bool get _cdRunning => _cdEnd != null;
  int get _cdLeft {
    if (_cdLeftWhenPaused != null) return _cdLeftWhenPaused!;
    if (_cdEnd == null) return _phase == _Phase.work ? (_timed ?? 0) : 0;
    final ms = _cdEnd!.difference(DateTime.now()).inMilliseconds;
    return (ms / 1000).ceil().clamp(0, 99999);
  }

  void _startCountdown(int seconds) {
    _cdTotal = seconds;
    _cdLeftWhenPaused = null;
    _lastBeep = -1;
    _cdEnd = DateTime.now().add(Duration(seconds: seconds));
  }

  void _stopCountdown() {
    _cdEnd = null;
    _cdLeftWhenPaused = null;
  }

  void _tick() {
    if (!mounted) return;
    if (_cdEnd != null && !_paused) {
      final left = _cdLeft;
      if (left <= 3 && left > 0 && left != _lastBeep) {
        _lastBeep = left;
        SystemSound.play(SystemSoundType.click);
        HapticFeedback.lightImpact();
      }
      if (left <= 0) {
        _stopCountdown();
        _countdownFinished();
      }
    }
    setState(() {});
  }

  Future<void> _alert() async {
    HapticFeedback.vibrate();
    for (var k = 0; k < 3; k++) {
      SystemSound.play(SystemSoundType.click);
      await Future.delayed(const Duration(milliseconds: 140));
    }
  }

  // ---------- flow ----------
  void _countdownFinished() {
    _alert();
    if (_phase == _Phase.work) {
      _completeSet();
    } else {
      // Rest over: go!
      _phase = _Phase.work;
      _goToNextOpenIfComplete();
      if (mounted) showSnack(context, 'GO! ${_cur['exercise_name']} – set ${_done[_i] + 1}');
    }
  }

  void _completeSet() {
    _stopCountdown();
    if (!_complete(_i)) _done[_i]++;
    HapticFeedback.mediumImpact();
    if (_allComplete) {
      setState(() {});
      _finish(auto: true);
      return;
    }
    final rest = _rest(_i);
    if (rest > 0) {
      _phase = _Phase.rest;
      _startCountdown(rest);
    } else {
      _phase = _Phase.work;
      _goToNextOpenIfComplete();
    }
    setState(() {});
  }

  /// If the current exercise is finished, move to the next one that still has sets left.
  void _goToNextOpenIfComplete() {
    if (!_complete(_i)) return;
    for (var k = 1; k <= _ex.length; k++) {
      final j = (_i + k) % _ex.length;
      if (!_complete(j)) {
        _i = j;
        return;
      }
    }
  }

  void _jumpTo(int i) {
    setState(() {
      _stopCountdown();
      _i = i;
      _phase = _Phase.work;
    });
  }

  void _togglePause() {
    setState(() {
      if (_paused) {
        _pausedTotal += DateTime.now().difference(_pausedAt!);
        _pausedAt = null;
        if (_cdWasRunning && _cdLeftWhenPaused != null) {
          final left = _cdLeftWhenPaused!;
          _cdLeftWhenPaused = null;
          _cdEnd = DateTime.now().add(Duration(seconds: left));
        }
        _cdWasRunning = false;
      } else {
        _cdWasRunning = _cdEnd != null;
        if (_cdEnd != null) {
          _cdLeftWhenPaused = _cdLeft;
          _cdEnd = null;
        }
        _pausedAt = DateTime.now();
      }
    });
  }

  void _toggleTimedSet() {
    if (_paused) _togglePause();
    setState(() {
      if (_cdRunning) {
        // pause this exercise's countdown only
        _cdLeftWhenPaused = _cdLeft;
        _cdEnd = null;
      } else if (_cdLeftWhenPaused != null) {
        final left = _cdLeftWhenPaused!;
        _cdLeftWhenPaused = null;
        _cdEnd = DateTime.now().add(Duration(seconds: left));
      } else {
        _startCountdown(_timed!);
      }
    });
  }

  void _addRest(int seconds) {
    setState(() {
      if (_cdEnd != null) {
        _cdEnd = _cdEnd!.add(Duration(seconds: seconds));
        _cdTotal += seconds;
      } else if (_cdLeftWhenPaused != null) {
        _cdLeftWhenPaused = _cdLeftWhenPaused! + seconds;
        _cdTotal += seconds;
      }
    });
  }

  void _skipRest() {
    setState(() {
      _stopCountdown();
      _phase = _Phase.work;
      _goToNextOpenIfComplete();
    });
  }

  Future<void> _finish({bool auto = false}) async {
    if (_saving) return;
    if (!auto) {
      final ok = await confirm(context, 'Finish workout?',
          'You did $_setsDoneTotal of $_setsTotal sets in ${clockText(_elapsed)}. Save this workout?',
          ok: 'Finish & save');
      if (!ok) return;
    }
    if (!_paused) _togglePause(); // freeze the clock
    _ticker?.cancel();
    setState(() => _saving = true);
    final exercisesDone = List.generate(_ex.length, _complete).where((c) => c).length;
    var saved = true;
    try {
      await Api.post('/workout-sessions', {
        'plan_id': widget.planId,
        'title': widget.title,
        'day_of_week': widget.day,
        'duration_seconds': _elapsed,
        'exercises_done': exercisesDone,
        'exercises_total': _ex.length,
        'sets_done': _setsDoneTotal,
      });
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(_allComplete ? 'Workout complete! 🎉' : 'Good effort! 💪', textAlign: TextAlign.center),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _summaryRow(Icons.timer_outlined, 'Workout time', clockText(_elapsed)),
          _summaryRow(Icons.fitness_center, 'Exercises finished', '$exercisesDone / ${_ex.length}'),
          _summaryRow(Icons.repeat, 'Sets done', '$_setsDoneTotal / $_setsTotal'),
          const SizedBox(height: 8),
          Text(saved ? 'Saved to your workout history.' : 'Could not save (no connection to the server).',
              style: TextStyle(color: saved ? Colors.green.shade700 : Colors.red.shade700, fontSize: 13)),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))],
      ),
    );
    if (mounted) Navigator.pop(context, saved);
  }

  Widget _summaryRow(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, color: Fancy.violet),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
      );

  Future<void> _leave() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave workout?'),
        content: Text('You have done $_setsDoneTotal of $_setsTotal sets.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text('Discard')),
          TextButton(onPressed: () => Navigator.pop(c, 'stay'), child: const Text('Keep going')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Finish & save')),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') Navigator.pop(context, false);
    if (choice == 'save') _finish(auto: true);
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    if (_ex.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(widget.title)), body: const EmptyView('No exercises for this day'));
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _leave();
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text(weekdays[widget.day], style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: _paused ? 'Resume' : 'Pause',
              onPressed: _saving ? null : _togglePause,
              icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
            ),
            IconButton(tooltip: 'Finish', onPressed: _saving ? null : () => _finish(), icon: const Icon(Icons.flag_rounded)),
          ],
        ),
        body: Stack(children: [
          const Positioned.fill(child: GradientBackground()),
          SafeArea(
            child: Column(children: [
              _sessionBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(children: [
                    const SizedBox(height: 8),
                    _ring(),
                    const SizedBox(height: 18),
                    _exerciseCard(),
                    const SizedBox(height: 16),
                    _controls(),
                    const SizedBox(height: 12),
                  ]),
                ),
              ),
              _exerciseStrip(),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _sessionBar() {
    final progress = _setsTotal == 0 ? 0.0 : _setsDoneTotal / _setsTotal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(children: [
        Row(children: [
          const Icon(Icons.timer_outlined, color: Colors.white70, size: 20),
          const SizedBox(width: 6),
          Text(clockText(_elapsed),
              style: const TextStyle(
                  color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(width: 8),
          Text(_paused ? 'PAUSED' : 'workout time',
              style: TextStyle(color: _paused ? Fancy.orange : Colors.white60, fontWeight: _paused ? FontWeight.w800 : FontWeight.w400)),
          const Spacer(),
          Text('$_setsDoneTotal / $_setsTotal sets', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: Colors.white.withValues(alpha: 0.15),
            color: Fancy.orange,
          ),
        ),
      ]),
    );
  }

  Widget _ring() {
    final timed = _timed;
    final resting = _phase == _Phase.rest;
    final sets = _sets(_i);
    double value;
    Widget center;
    Color color;
    if (resting) {
      color = Fancy.cyan;
      value = _cdTotal == 0 ? 0 : _cdLeft / _cdTotal;
      center = Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('REST', style: TextStyle(color: Fancy.cyan, fontWeight: FontWeight.w900, letterSpacing: 4)),
        Text(clockText(_cdLeft), style: _bigNumber),
        Text(_nextLabel(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13)),
      ]);
    } else if (timed != null) {
      color = Fancy.orange;
      final total = _cdRunning || _cdLeftWhenPaused != null ? _cdTotal : timed;
      value = total == 0 ? 0 : _cdLeft / total;
      center = Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_cdRunning ? 'GO!' : 'TIMED', style: const TextStyle(color: Fancy.orange, fontWeight: FontWeight.w900, letterSpacing: 4)),
        Text(clockText(_cdLeft), style: _bigNumber),
        Text('Set ${(_done[_i] + 1).clamp(1, sets)} of $sets', style: const TextStyle(color: Colors.white70)),
      ]);
    } else {
      color = Fancy.pink;
      value = _done[_i] / sets;
      center = Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_complete(_i) ? 'DONE' : 'SET ${_done[_i] + 1} of $sets',
            style: const TextStyle(color: Fancy.pink, fontWeight: FontWeight.w900, letterSpacing: 2)),
        Text('${_cur['reps']}', style: _bigNumber),
        const Text('reps', style: TextStyle(color: Colors.white70, fontSize: 16)),
      ]);
    }
    return SizedBox(
      width: 250,
      height: 250,
      child: Stack(alignment: Alignment.center, children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.06),
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 40, spreadRadius: 2)],
          ),
        ),
        SizedBox.expand(
          child: CircularProgressIndicator(
            value: value.clamp(0.0, 1.0),
            strokeWidth: 14,
            strokeCap: StrokeCap.round,
            backgroundColor: Colors.white.withValues(alpha: 0.12),
            color: color,
          ),
        ),
        Padding(padding: const EdgeInsets.all(28), child: FittedBox(child: center)),
      ]),
    );
  }

  static const _bigNumber = TextStyle(
      color: Colors.white, fontSize: 56, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()]);

  String _nextLabel() {
    if (!_complete(_i)) return 'Next: set ${_done[_i] + 1} of ${_sets(_i)}';
    for (var k = 1; k <= _ex.length; k++) {
      final j = (_i + k) % _ex.length;
      if (!_complete(j)) return 'Next: ${_ex[j]['exercise_name']}';
    }
    return '';
  }

  Widget _exerciseCard() {
    final timed = _timed;
    Widget chip(IconData icon, String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: Fancy.violet.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: Fancy.violet),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(color: Fancy.violet, fontWeight: FontWeight.w600, fontSize: 12)),
          ]),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: Fancy.softShadow()),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => showExerciseGuide(context, _cur),
          child: Stack(children: [
            ExerciseDemo(key: ValueKey('demo$_i'), name: '${_cur['exercise_name']}', height: 150),
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(gradient: Fancy.hotGradient, borderRadius: BorderRadius.circular(14)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.tips_and_updates_outlined, size: 14, color: Colors.white),
                  SizedBox(width: 4),
                  Text('Form tips', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Text('EXERCISE ${_i + 1} OF ${_ex.length}',
            style: TextStyle(color: Colors.grey.shade500, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
        const SizedBox(height: 4),
        Text('${_cur['exercise_name']}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Fancy.navy)),
        if (_cur['muscle_group'] != null)
          Text('${_cur['muscle_group']}', style: TextStyle(color: Colors.grey.shade600)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          chip(Icons.repeat, '${_sets(_i)} set${_sets(_i) == 1 ? '' : 's'}'),
          chip(timed != null ? Icons.timer_outlined : Icons.tag, timed != null ? clockText(timed) : '${_cur['reps']} reps'),
          chip(Icons.hourglass_bottom, 'rest ${_rest(_i)}s'),
        ]),
        if (_cur['notes'] != null && '${_cur['notes']}'.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.lightbulb_outline, size: 18, color: Fancy.orange),
            const SizedBox(width: 6),
            Expanded(child: Text('${_cur['notes']}', style: TextStyle(color: Colors.grey.shade700))),
          ]),
        ],
      ]),
    );
  }

  Widget _controls() {
    if (_phase == _Phase.rest) {
      return Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _addRest(15),
            icon: const Icon(Icons.add),
            label: const Text('15 s'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              side: const BorderSide(color: Colors.white54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: GradientButton(
            gradient: Fancy.freshGradient,
            onPressed: _skipRest,
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.skip_next_rounded),
              SizedBox(width: 6),
              Text('SKIP REST'),
            ]),
          ),
        ),
      ]);
    }
    if (_complete(_i)) {
      return GradientButton(
        gradient: Fancy.freshGradient,
        onPressed: () => setState(_goToNextOpenIfComplete),
        child: const Text('NEXT EXERCISE'),
      );
    }
    final timed = _timed;
    if (timed != null) {
      final running = _cdRunning;
      final started = running || _cdLeftWhenPaused != null;
      return Row(children: [
        Expanded(
          flex: 2,
          child: GradientButton(
            onPressed: _toggleTimedSet,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
              const SizedBox(width: 6),
              Text(running ? 'PAUSE' : (started ? 'RESUME' : 'START')),
            ]),
          ),
        ),
        if (started) ...[
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton(
              onPressed: _completeSet,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                side: const BorderSide(color: Colors.white54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('Done'),
            ),
          ),
        ],
      ]);
    }
    return GradientButton(
      onPressed: _completeSet,
      child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.check_rounded),
        SizedBox(width: 6),
        Text('SET DONE'),
      ]),
    );
  }

  Widget _exerciseStrip() {
    return Container(
      height: 64,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _ex.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, j) {
          final active = j == _i;
          final complete = _complete(j);
          return GestureDetector(
            onTap: _saving ? null : () => _jumpTo(j),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                gradient: active ? Fancy.hotGradient : null,
                color: active ? null : Colors.white.withValues(alpha: complete ? 0.22 : 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(complete ? Icons.check_circle : Icons.circle_outlined, size: 18, color: complete ? Fancy.green : Colors.white70),
                const SizedBox(width: 6),
                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${_ex[j]['exercise_name']}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                  Text('${_done[j]}/${_sets(j)} sets', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }
}
