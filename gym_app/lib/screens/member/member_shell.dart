import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../auth.dart';
import '../../utils.dart';
import '../../widgets/exercise_demo.dart';
import '../../widgets/fancy.dart';
import '../../widgets/sections.dart';
import '../common_screens.dart';
import 'workout_session_screen.dart';

/// Opens the workout timer for one day of a plan. Returns true if a session was saved.
Future<bool> startWorkout(BuildContext context, Map plan, int day, List exercises) async {
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => WorkoutSessionScreen(
        title: '${plan['title']}',
        planId: plan['id'] is int ? plan['id'] as int : int.tryParse('${plan['id']}'),
        day: day,
        exercises: exercises,
      ),
    ),
  );
  return saved == true;
}

/// Workout history; works with an older server too (then shows nothing).
Future<Map> loadSessions() async {
  try {
    return Map.from(await Api.get('/workout-sessions'));
  } catch (_) {
    return {};
  }
}

/// Member app: membership status, workouts with timer, history, progress, profile.
class MemberShell extends StatefulWidget {
  const MemberShell({super.key});

  @override
  State<MemberShell> createState() => _MemberShellState();
}

class _MemberShellState extends State<MemberShell> {
  int _index = 0;
  int _refresh = 0; // bump to reload tabs after a workout
  static const _titles = ['Home', 'My workouts', 'History', 'My progress', 'Profile'];

  void _reloadAll() => setState(() => _refresh++);

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final id = auth.memberId ?? 0;
    final pages = [
      _MemberHome(key: ValueKey('home$_refresh'), memberId: id, onWorkoutSaved: _reloadAll),
      _WorkoutsTab(key: ValueKey('workouts$_refresh'), memberId: id, onWorkoutSaved: _reloadAll),
      _HistoryTab(key: ValueKey('history$_refresh'), memberId: id),
      _listTab('/members/$id/progress', (l) => ProgressView(l)),
      const ProfileScreen(embedded: true),
    ];
    return Theme(
      data: Fancy.memberTheme(Theme.of(context)),
      child: Scaffold(
        appBar: AppBar(
          flexibleSpace: Container(decoration: const BoxDecoration(gradient: Fancy.darkGradient)),
          title: Text(_index == 0 ? 'Hi, ${auth.name.split(' ').first} 👋' : _titles[_index]),
          actions: [
            IconButton(
              tooltip: 'Notifications',
              icon: const Icon(Icons.notifications_outlined),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
            ),
          ],
        ),
        body: pages[_index],
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.fitness_center), label: 'Workouts'),
            NavigationDestination(icon: Icon(Icons.history), label: 'History'),
            NavigationDestination(
                icon: Icon(Icons.monitor_weight_outlined), selectedIcon: Icon(Icons.monitor_weight), label: 'Progress'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
          ],
        ),
      ),
    );
  }

  Widget _listTab(String path, Widget Function(List) view) => AsyncView<List>(
        key: ValueKey('$path$_refresh'),
        load: () async => List.from(await Api.get(path)),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(14), children: [view(list)]),
      );
}

// ======================= HOME =======================

class _MemberHome extends StatelessWidget {
  final int memberId;
  final VoidCallback onWorkoutSaved;
  const _MemberHome({super.key, required this.memberId, required this.onWorkoutSaved});

  @override
  Widget build(BuildContext context) {
    return AsyncView<List>(
      load: () async => List.from(await Future.wait([
        Api.get('/members/$memberId'),
        Api.get('/members/$memberId/workouts'),
        Api.get('/notifications'),
        loadSessions(),
      ])),
      builder: (context, data, reload) {
        final m = data[0] as Map;
        final workouts = data[1] as List;
        final unread = toNum((data[2] as Map)['unread']);
        final sessions = data[3] as Map;
        final week = (sessions['week'] as Map?) ?? {};
        final recent = ((sessions['sessions'] as List?) ?? []).take(3).toList();
        final ms = m['membership'] as Map;
        final today = DateTime.now().weekday; // 1 = Monday
        final plan = workouts.isEmpty ? null : workouts.first as Map;
        final todays = plan == null
            ? <dynamic>[]
            : ((plan['exercises'] as List?) ?? []).where((e) => e['day_of_week'] == today).toList();

        return ListView(padding: EdgeInsets.zero, children: [
          _Hero(member: m, membership: ms, onChanged: reload),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: FancyStat(
                    value: '${m['attendance']?['visits_this_month'] ?? 0}',
                    label: 'Visits this month',
                    icon: Icons.event_available,
                    gradient: Fancy.coolGradient,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FancyStat(
                    value: '${week['count'] ?? 0}',
                    label: 'Workouts this week',
                    icon: Icons.local_fire_department,
                    gradient: Fancy.hotGradient,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FancyStat(
                    value: '${week['minutes'] ?? 0}',
                    label: 'Minutes this week',
                    icon: Icons.timer_outlined,
                    gradient: Fancy.freshGradient,
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              _TodayWorkout(
                plan: plan,
                today: today,
                exercises: todays,
                onStart: () async {
                  if (await startWorkout(context, plan!, today, todays)) onWorkoutSaved();
                },
              ),
              if (recent.isNotEmpty) ...[
                const SectionTitle('Recent workouts'),
                for (final s in recent) SessionTile(s as Map),
              ],
              SectionTitle('Membership', trailing: unread > 0 ? _UnreadBadge(unread.toInt()) : null),
              MembershipCard(ms),
              const SectionTitle('My trainer'),
              FancyCard(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(gradient: Fancy.coolGradient, borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.sports, color: Colors.white),
                  ),
                  title: Text('${m['trainer_name'] ?? 'Not assigned yet'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: m['trainer_phone'] == null ? null : Text('${m['trainer_phone']}'),
                ),
              ),
            ]),
          ),
        ]);
      },
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  final int count;
  const _UnreadBadge(this.count);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(gradient: Fancy.hotGradient, borderRadius: BorderRadius.circular(20)),
        child: Text('$count new notification${count == 1 ? '' : 's'}',
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// Dark gradient header: date, motivation, membership days, check-in button.
class _Hero extends StatelessWidget {
  final Map member;
  final Map membership;
  final Future<void> Function() onChanged;
  const _Hero({required this.member, required this.membership, required this.onChanged});

  static const _quotes = [
    'Every rep counts. Let’s go!',
    'Stronger than yesterday.',
    'Small steps, big results.',
    'Show up. Work hard. Repeat.',
    'Your only limit is you.',
    'Sweat now, shine later.',
    'Consistency beats intensity.',
  ];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final status = '${membership['status'] ?? 'none'}';
    final cur = membership['current'] as Map?;
    final daysLeft = cur == null ? null : toNum(cur['days_left']).toInt();
    final checkedIn = toNum(member['attendance']?['checked_in_now']) > 0;
    final canCheckIn = status == 'active';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
      decoration: const BoxDecoration(
        gradient: Fancy.darkGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${weekdays[now.weekday]}, ${now.day} ${months[now.month - 1]}'.toUpperCase(),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(_quotes[now.weekday - 1],
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 14),
        Row(children: [
          _pill(
            icon: status == 'active' ? Icons.verified : Icons.info_outline,
            text: status == 'active'
                ? '${cur?['plan_name'] ?? 'Active'} • $daysLeft day${daysLeft == 1 ? '' : 's'} left'
                : (status == 'none' ? 'No membership yet' : 'Membership ${cap(status)}'),
            color: status == 'active' ? ((daysLeft ?? 99) <= 7 ? Fancy.orange : Fancy.green) : Fancy.pink,
          ),
          if (checkedIn) ...[
            const SizedBox(width: 8),
            _pill(icon: Icons.location_on, text: 'In the gym', color: Fancy.cyan),
          ],
        ]),
        const SizedBox(height: 16),
        GradientButton(
          gradient: checkedIn ? Fancy.freshGradient : Fancy.hotGradient,
          onPressed: (canCheckIn || checkedIn)
              ? () async {
                  final ok = await runAction(
                    context,
                    () => Api.post(checkedIn ? '/attendance/check-out' : '/attendance/check-in'),
                    success: checkedIn ? 'Checked out. Great workout!' : 'Checked in. Have a good session!',
                  );
                  if (ok) onChanged();
                }
              : null,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(checkedIn ? Icons.logout_rounded : Icons.login_rounded),
            const SizedBox(width: 8),
            Text(checkedIn ? 'CHECK OUT' : (canCheckIn ? 'CHECK IN' : 'CHECK-IN NEEDS AN ACTIVE MEMBERSHIP'),
                style: TextStyle(fontSize: canCheckIn || checkedIn ? 16 : 12)),
          ]),
        ),
      ]),
    );
  }

  Widget _pill({required IconData icon, required String text, required Color color}) => Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.6)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(text,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ]),
        ),
      );
}

/// "Today's workout" card with the exercise list and a big START button.
class _TodayWorkout extends StatelessWidget {
  final Map? plan;
  final int today;
  final List exercises;
  final VoidCallback onStart;
  const _TodayWorkout({required this.plan, required this.today, required this.exercises, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final restDay = exercises.isEmpty;
    final totalSets = exercises.fold<num>(0, (s, e) => s + toNum(e['sets']));
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: Fancy.softShadow()),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(gradient: restDay ? Fancy.coolGradient : Fancy.hotGradient),
          child: Row(children: [
            Icon(restDay ? Icons.self_improvement : Icons.local_fire_department, color: Colors.white, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text("TODAY'S WORKOUT • ${weekdays[today].toUpperCase()}",
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                Text(
                  plan == null ? 'No plan yet' : (restDay ? 'Rest & recover' : '${plan!['title']}'),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ]),
            ),
            if (!restDay)
              Text('${exercises.length} ex • $totalSets sets',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
          ]),
        ),
        if (restDay)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              plan == null
                  ? 'Your trainer has not given you a workout plan yet. Ask at the front desk.'
                  : 'No exercises planned today. Stretch, walk, drink water and sleep well. 💧',
              style: TextStyle(color: Colors.grey.shade700),
            ),
          )
        else ...[
          for (var k = 0; k < exercises.length; k++)
            ListTile(
              dense: true,
              onTap: () => showExerciseGuide(context, exercises[k] as Map),
              leading: CircleAvatar(
                radius: 15,
                backgroundColor: Fancy.violet.withValues(alpha: 0.10),
                child: Text('${k + 1}', style: const TextStyle(color: Fancy.violet, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
              title: Text('${exercises[k]['exercise_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: exercises[k]['muscle_group'] == null ? null : Text('${exercises[k]['muscle_group']}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (exerciseSeconds(exercises[k]['reps']) != null)
                  const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.timer_outlined, size: 16, color: Fancy.orange)),
                Text('${exercises[k]['sets']} × ${exercises[k]['reps']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 6),
                const Icon(Icons.play_circle_outline, size: 20, color: Fancy.pink),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: GradientButton(
              onPressed: onStart,
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.play_arrow_rounded, size: 26),
                SizedBox(width: 6),
                Text('START WORKOUT'),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

/// One finished workout from the timer.
class SessionTile extends StatelessWidget {
  final Map s;
  const SessionTile(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    final complete = toNum(s['exercises_total']) > 0 && toNum(s['exercises_done']) >= toNum(s['exercises_total']);
    return FancyCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: ListTile(
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: complete ? Fancy.freshGradient : Fancy.hotGradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(complete ? Icons.emoji_events : Icons.fitness_center, color: Colors.white, size: 22),
        ),
        title: Text('${s['title'] ?? 'Workout'}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${fmtDate(s['started_at'])} • ${s['sets_done']} set${toNum(s['sets_done']) == 1 ? '' : 's'} • '
            '${s['exercises_done']}/${s['exercises_total']} exercises'),
        trailing: Text(clockText(toNum(s['duration_seconds']).toInt()),
            style: const TextStyle(fontWeight: FontWeight.w900, color: Fancy.navy, fontSize: 15)),
      ),
    );
  }
}

// ======================= WORKOUTS =======================

class _WorkoutsTab extends StatelessWidget {
  final int memberId;
  final VoidCallback onWorkoutSaved;
  const _WorkoutsTab({super.key, required this.memberId, required this.onWorkoutSaved});

  @override
  Widget build(BuildContext context) {
    return AsyncView<List>(
      load: () async => List.from(await Api.get('/members/$memberId/workouts')),
      builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(14), children: [
        if (list.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(gradient: Fancy.coolGradient, borderRadius: BorderRadius.circular(18)),
            child: const Row(children: [
              Icon(Icons.timer_outlined, color: Colors.white),
              SizedBox(width: 10),
              Expanded(
                child: Text('Tap an exercise to see how to do it. Tap Start on a day to begin the guided timer.',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        WorkoutPlansView(
          list,
          onStart: (plan, day, exercises) async {
            if (await startWorkout(context, plan, day, exercises)) onWorkoutSaved();
          },
        ),
      ]),
    );
  }
}

// ======================= HISTORY =======================

class _HistoryTab extends StatelessWidget {
  final int memberId;
  const _HistoryTab({super.key, required this.memberId});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        Container(
          color: Colors.white,
          child: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [Tab(text: 'Workouts'), Tab(text: 'Payments'), Tab(text: 'Attendance'), Tab(text: 'Memberships')],
          ),
        ),
        Expanded(
          child: TabBarView(children: [
            AsyncView<Map>(
              load: loadSessions,
              builder: (context, data, reload) {
                final list = (data['sessions'] as List?) ?? [];
                final total = (data['total'] as Map?) ?? {};
                return ListView(padding: const EdgeInsets.all(14), children: [
                  if (list.isEmpty)
                    const EmptyView('No workouts yet.\nStart one from the Home or Workouts tab.', icon: Icons.timer_outlined)
                  else ...[
                    Row(children: [
                      Expanded(
                        child: FancyStat(
                            value: '${total['count'] ?? 0}', label: 'Total workouts', icon: Icons.emoji_events, gradient: Fancy.hotGradient),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FancyStat(
                            value: '${total['minutes'] ?? 0}', label: 'Total minutes', icon: Icons.timer, gradient: Fancy.freshGradient),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    for (final s in list) SessionTile(s as Map),
                  ],
                ]);
              },
            ),
            _tab('/members/$memberId/payments', (l) => PaymentsList(l)),
            _tab('/members/$memberId/attendance', (l) => AttendanceList(l)),
            _tab('/members/$memberId/memberships', (l) => Column(children: [
                  if (l.isEmpty) const EmptyView('No memberships yet'),
                  for (final ms in l)
                    Card(
                      child: ListTile(
                        title: Text('${ms['plan_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${fmtDate(ms['start_date'])} → ${fmtDate(ms['end_date'])}\nTotal ${money(ms['total_amount'])} • Paid ${money(ms['paid'])}${toNum(ms['due']) > 0 ? ' • Due ${money(ms['due'])}' : ''}'),
                        isThreeLine: true,
                        trailing: StatusChip('${ms['status']}'),
                      ),
                    ),
                ])),
          ]),
        ),
      ]),
    );
  }

  Widget _tab(String path, Widget Function(List) view) => AsyncView<List>(
        load: () async => List.from(await Api.get(path)),
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(14), children: [view(list)]),
      );
}
