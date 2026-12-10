import 'package:flutter/material.dart';

import '../../api.dart';
import '../../utils.dart';
import '../member_detail_screen.dart';
import 'dialogs.dart';

/// FR-07: due payments + recent payment history.
class PaymentsScreen extends StatelessWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        const TabBar(tabs: [Tab(text: 'Due payments'), Tab(text: 'Recent payments')]),
        Expanded(
          child: TabBarView(children: [
            AsyncView<List>(
              load: () async => List.from(await Api.get('/payments/due')),
              builder: (context, list, reload) {
                final total = list.fold<num>(0, (s, d) => s + toNum(d['due']));
                return ListView(padding: const EdgeInsets.all(12), children: [
                  Card(
                    color: Colors.orange.withValues(alpha: 0.08),
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber, color: Colors.orange),
                      title: Text('${list.length} membership(s) with money due'),
                      trailing: Text(money(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ),
                  if (list.isEmpty) const EmptyView('Nothing is due. All paid!', icon: Icons.check_circle_outline),
                  for (final d in list)
                    Card(
                      child: ListTile(
                        title: Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${d['plan_name']} • ${fmtDate(d['start_date'])} → ${fmtDate(d['end_date'])}\nPaid ${money(d['paid'])} of ${money(d['total_amount'])}'),
                        isThreeLine: true,
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberDetailScreen(memberId: d['member_id']))).then((_) => reload()),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(money(d['due']), style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold)),
                          SizedBox(
                            height: 30,
                            child: TextButton(
                              onPressed: () async {
                                if (await showPaymentDialog(context, membershipId: d['membership_id'], due: toNum(d['due']), title: 'Payment - ${d['name']}')) {
                                  reload();
                                }
                              },
                              child: const Text('Collect'),
                            ),
                          ),
                        ]),
                      ),
                    ),
                ]);
              },
            ),
            AsyncView<List>(
              load: () async => List.from(await Api.get('/payments', {'limit': 100})),
              builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(12), children: [
                if (list.isEmpty) const EmptyView('No payments yet', icon: Icons.payments_outlined),
                for (final p in list)
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.receipt_long, size: 20)),
                      title: Text('${p['member_name']}  •  ${money(p['amount'])}'),
                      subtitle: Text('${p['plan_name']} • ${cap('${p['method']}')}\n${p['receipt_no'] ?? ''}'),
                      isThreeLine: true,
                      trailing: Text(fmtDate(p['paid_at'])),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
