import 'package:flutter/material.dart';

import 'api.dart';
import 'app_state.dart';
import 'order_details_page.dart';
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

  static const _months = {
    'uz': ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust',
      'sentabr', 'oktabr', 'noyabr', 'dekabr'],
    'ru': ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа',
      'сентября', 'октября', 'ноября', 'декабря'],
  };

  String _day(DateTime? d) {
    if (d == null) return '';
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(d.year, d.month, d.day))
        .inDays;
    if (days == 0) return t('today');
    if (days == 1) return t('yesterday');
    final months = _months[AppState.instance.lang] ?? _months['ru']!;
    final year = d.year == now.year ? '' : ' ${d.year}';
    return '${d.day} ${months[d.month - 1]}$year';
  }

  String _time(DateTime? d) {
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}';
  }

  Widget _card(HistoryItem h) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.line),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => OrderDetailsPage(item: h))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: h.finished ? Brand.successBg : Brand.light, shape: BoxShape.circle),
            child: Icon(Icons.local_taxi,
                color: h.finished ? Brand.rind : Brand.grey, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('${t('trip')}, ${_time(h.time)}',
                          style: man(16, weight: FontWeight.w800)),
                    ),
                    if (h.finished)
                      Text("${money(h.sum)} ${t('sum')}",
                          style: unb(14, color: Brand.rind)),
                  ],
                ),
                const SizedBox(height: 2),
                Text('№${h.orderId}',
                    style: man(13, weight: FontWeight.w700, color: Brand.grey)),
                if (!h.finished) ...[
                  const SizedBox(height: 2),
                  Text(t('canceled'),
                      style: man(13, weight: FontWeight.w700, color: Brand.danger)),
                ],
                if (h.from.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(h.from,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: man(14, color: Brand.grey)),
                ],
                if (h.to.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text('→ ${h.to}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: man(14, color: Brand.grey)),
                ],
              ],
            ),
          ),
        ],
            ),
          ),
        ),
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
          final rows = <Widget>[];
          var lastDay = '';
          for (final h in items) {
            final day = _day(h.time);
            if (day != lastDay) {
              lastDay = day;
              rows.add(Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 10),
                child: Text(day, style: man(14, weight: FontWeight.w700, color: Brand.grey)),
              ));
            }
            rows.add(_card(h));
          }
          return ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 24), children: rows);
        },
      ),
    );
  }
}
