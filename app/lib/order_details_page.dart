import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'app_state.dart';
import 'more_pages.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Одна поездка из истории: куда, когда, сколько, тариф, машина, номер заказа.
class OrderDetailsPage extends StatefulWidget {
  const OrderDetailsPage({super.key, required this.item});
  final HistoryItem item; // что уже знаем из списка — показываем сразу

  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  OrderStatus? _s;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await Api.orderStatus(widget.item.orderId);
      if (mounted) setState(() => _s = s);
    } catch (_) {
      // нет связи — покажем то, что есть из списка
    }
    if (mounted) setState(() => _loading = false);
  }

  static const _months = {
    'uz': ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust',
      'sentabr', 'oktabr', 'noyabr', 'dekabr'],
    'ru': ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа',
      'сентября', 'октября', 'ноября', 'декабря'],
  };

  String _when(DateTime? d) {
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    final months = _months[AppState.instance.lang] ?? _months['ru']!;
    final year = d.year == DateTime.now().year ? '' : ' ${d.year}';
    return '${d.day} ${months[d.month - 1]}$year, ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.item;
    final s = _s;
    final from = (s?.from.isNotEmpty ?? false) ? s!.from : h.from;
    final to = (s?.to.isNotEmpty ?? false) ? s!.to : h.to;
    final sum = s?.sum ?? h.sum;
    final aborted = s != null ? s.stateKind == 'aborted' : !h.finished;
    final when = s?.sourceTime ?? s?.created ?? h.time;
    final title = (s?.tariff.isNotEmpty ?? false) ? s!.tariff : t('trip');
    int? minutes;
    final st = s?.sourceTime;
    final ft = s?.finishTime;
    if (!aborted && st != null && ft != null && ft.isAfter(st)) {
      minutes = ft.difference(st).inMinutes;
    }

    return Scaffold(
      backgroundColor: Brand.milk,
      appBar: AppBar(
        backgroundColor: Brand.milk,
        surfaceTintColor: Brand.milk,
        title: Text(t('trip'), style: unb(17)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          // машина тарифа и заголовок
          Center(
            child: SizedBox(
              height: 72,
              child: (s?.tariffCar.isNotEmpty ?? false)
                  ? Image.asset('assets/${s!.tariffCar}.png',
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.local_taxi, size: 56, color: Brand.rind))
                  : const Icon(Icons.local_taxi, size: 56, color: Brand.rind),
            ),
          ),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: unb(20)),
          const SizedBox(height: 4),
          Text(_when(when),
              textAlign: TextAlign.center, style: man(15, color: Brand.grey)),
          const SizedBox(height: 10),
          // Номер заказа сверху, на виду: по нему клиент обращается в поддержку.
          Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Clipboard.setData(ClipboardData(text: '${h.orderId}'));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(t('copied')),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 2),
                ));
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Brand.light,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${t('order_id')}: ', style: man(14, color: Brand.grey)),
                    Text('№${h.orderId}', style: man(15, weight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    Icon(Icons.copy_rounded, size: 16, color: Brand.grey),
                  ],
                ),
              ),
            ),
          ),
          if (aborted) ...[
            const SizedBox(height: 6),
            Text(t('canceled'),
                textAlign: TextAlign.center,
                style: man(14, weight: FontWeight.w700, color: Brand.danger)),
          ],
          const SizedBox(height: 18),
          _box(
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SupportPage())),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  children: [
                    Icon(Icons.headset_mic_outlined, color: Brand.ink),
                    const SizedBox(height: 4),
                    Text(t('support'), style: man(13, weight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _box(
            child: Column(
              children: [
                _map(s?.fromPoint, s?.toPoint),
                _addrRow(Icons.radio_button_checked, Brand.rind, from, null),
                Divider(height: 1, indent: 52, color: Brand.line),
                _addrRow(Icons.flag_rounded, Brand.danger, to,
                    minutes == null ? null : '$minutes ${t('min_on_way')}'),
              ],
            ),
          ),
          if (s != null && (s.driverName.isNotEmpty || s.car.isNotEmpty)) ...[
            const SizedBox(height: 22),
            Text(t('details'), style: unb(17)),
            const SizedBox(height: 8),
            if (s.driverName.isNotEmpty) _line(s.driverName, t('driver'), null),
            if (s.car.isNotEmpty)
              _line(
                s.car,
                s.tariff.isEmpty
                    ? t('car')
                    : (AppState.instance.lang == 'uz'
                        ? '${s.tariff} ${t('by_tariff')}'
                        : '${t('by_tariff')} ${s.tariff}'),
                s.carNumber.isEmpty ? null : s.carNumber,
              ),
          ],
          const SizedBox(height: 22),
          Text(t('cost'), style: unb(17)),
          const SizedBox(height: 10),
          _box(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _sumRow(t('ride'), sum, bold: false),
                  Divider(height: 24, color: Brand.line),
                  _sumRow(t('total'), aborted ? 0 : sum, bold: true),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: Brand.milk,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Expanded(child: Text(t('cash'), style: man(15, weight: FontWeight.w600))),
                        const Icon(Icons.payments_outlined, color: Brand.rind),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Center(
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Brand.rind))),
            ),
        ],
      ),
    );
  }

  Widget _box({required Widget child}) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.line),
      ),
      child: Material(color: Colors.transparent, child: child),
    );
  }

  /// Маленькая карта с точками «откуда» и «куда», без жестов.
  Widget _map(LatLng? a, LatLng? b) {
    final pts = <LatLng>[if (a != null) a, if (b != null) b];
    if (pts.isEmpty) return const SizedBox.shrink();
    final options = pts.length == 2 && metersBetween(pts[0], pts[1]) > 30
        ? MapOptions(
            initialCameraFit: CameraFit.coordinates(
              coordinates: pts,
              padding: const EdgeInsets.fromLTRB(40, 90, 40, 30),
              maxZoom: 16,
            ),
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
          )
        : MapOptions(
            initialCenter: pts.first,
            initialZoom: 15,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
          );
    return SizedBox(
      height: 200,
      child: IgnorePointer(
        child: FlutterMap(
          options: options,
          children: [
            const BaseMap(),
            if (pts.length == 2)
              PolylineLayer(polylines: <Polyline>[
                Polyline(
                  points: pts,
                  strokeWidth: 3,
                  color: Brand.ink.withAlpha(110),
                  pattern: StrokePattern.dotted(),
                ),
              ]),
            MarkerLayer(markers: <Marker>[
              if (b != null) destinationMarker(b),
              if (a != null) logoMarker(a),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _addrRow(IconData icon, Color color, String text, String? sub) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text.isEmpty ? '—' : text, style: man(15, weight: FontWeight.w600)),
                if (sub != null) Text(sub, style: man(13, color: Brand.grey)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(String title, String sub, String? right) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: man(16, weight: FontWeight.w700)),
                Text(sub, style: man(13, color: Brand.grey)),
              ],
            ),
          ),
          if (right != null) Text(right, style: man(15, weight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _sumRow(String label, num value, {required bool bold}) {
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: man(bold ? 17 : 15, weight: bold ? FontWeight.w800 : FontWeight.w500)),
        ),
        Text("${money(value)} ${t('sum')}",
            style: bold ? unb(17, color: Brand.rind) : man(15, weight: FontWeight.w600)),
      ],
    );
  }
}
