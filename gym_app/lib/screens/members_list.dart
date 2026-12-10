import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../utils.dart';
import 'admin/member_form_screen.dart';
import 'member_detail_screen.dart';

/// Member list with search + status filter.
/// Admin sees all members (and can add); a trainer sees only assigned members.
class MembersList extends StatefulWidget {
  final bool canAdd;
  const MembersList({super.key, this.canAdd = false});

  @override
  State<MembersList> createState() => _MembersListState();
}

class _MembersListState extends State<MembersList> {
  String _q = '';
  String _status = '';
  Timer? _debounce;
  final _key = GlobalKey<AsyncViewState<List>>();

  void _search(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _q = v;
      _key.currentState?.reload();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _open(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => MemberDetailScreen(memberId: id)));
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: widget.canAdd
          ? FloatingActionButton.extended(
              onPressed: () async {
                final id = await Navigator.push<int>(context, MaterialPageRoute(builder: (_) => const MemberFormScreen()));
                _key.currentState?.reload();
                if (id != null) _open(id);
              },
              icon: const Icon(Icons.person_add),
              label: const Text('Add member'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search name, email or phone'),
            onChanged: _search,
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final s in const ['', 'active', 'expired', 'pending', 'frozen', 'none'])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(s.isEmpty ? 'All' : (s == 'none' ? 'No plan' : cap(s))),
                  selected: _status == s,
                  onSelected: (_) {
                    setState(() => _status = s);
                    _key.currentState?.reload();
                  },
                ),
              ),
          ]),
        ),
        Expanded(
          child: AsyncView<List>(
            key: _key,
            load: () async => List.from(await Api.get('/members', {'q': _q, 'status': _status})),
            builder: (context, list, reload) => ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
              children: [
                Padding(padding: const EdgeInsets.all(4), child: Text('${list.length} member(s)', style: const TextStyle(color: Colors.grey))),
                if (list.isEmpty) const EmptyView('No members found', icon: Icons.person_search),
                for (final m in list)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(child: Text('${m['name']}'.isNotEmpty ? '${m['name']}'[0].toUpperCase() : '?')),
                      title: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        '${m['phone'] ?? m['email']}',
                        if (m['plan_name'] != null) '${m['plan_name']} until ${fmtDate(m['end_date'])}',
                        if (m['trainer_name'] != null) 'Trainer: ${m['trainer_name']}',
                      ].join('\n')),
                      isThreeLine: m['plan_name'] != null || m['trainer_name'] != null,
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        StatusChip('${m['membership_status']}', label: m['membership_status'] == 'none' ? 'No plan' : null),
                        if (toNum(m['total_due']) > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('Due ${money(m['total_due'])}', style: TextStyle(color: Colors.orange.shade800, fontSize: 12)),
                          ),
                      ]),
                      onTap: () => _open(m['id']),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
