import 'package:flutter/material.dart';

import 'api.dart';
import 'strings.dart';
import 'theme.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late Future<List<HistoryItem>> _future;

  @override
  void initState() {
    super.initState();
    _future = Api.history();
  }

  String _date(DateTime? d) {
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}  ${two(d.hour)}:${two(d.minute)}';
  }

  Widget _card(HistoryItem h) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_date(h.time),
                    style: man(13, weight: FontWeight.w600, color: Brand.grey)),
              ),
              if (h.finished)
                Text("${money(h.sum)} ${t('sum')}", style: unb(14, color: Brand.rind))
              else
                Text(t('canceled'),
                    style: man(13, weight: FontWeight.w700, color: Brand.danger)),
            ],
          ),
          const SizedBox(height: 10),
          if (h.from.isNotEmpty) Text(h.from, style: man(15, weight: FontWeight.w600)),
          if (h.to.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('→ ${h.to}', style: man(15, weight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.milk,
        surfaceTintColor: Brand.milk,
        title: Text(t('history'), style: unb(17)),
      ),
      body: FutureBuilder<List<HistoryItem>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator(color: Brand.rind));
          }
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(e is ApiException ? e.message : t('err_network'),
                    textAlign: TextAlign.center,
                    style: man(15, weight: FontWeight.w600, color: Brand.danger)),
              ),
            );
          }
          final items = snapshot.data ?? <HistoryItem>[];
          if (items.isEmpty) {
            return Center(child: Text(t('no_history'), style: man(15, color: Brand.grey)));
          }
          return ListView.builder(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            itemCount: items.length,
            itemBuilder: (_, i) => _card(items[i]),
          );
        },
      ),
    );
  }
}
