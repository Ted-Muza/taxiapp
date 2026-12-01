import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_state.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Экран заказа: поиск машины, водитель в пути, поездка, завершение.
class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.orderId});

  final int orderId;

  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> with SingleTickerProviderStateMixin {
  final MapController _map = MapController();
  Timer? _timer;
  OrderStatus? _status;
  String? _error;
  bool _busy = false;
  bool _movedToCar = false;

  // Машина плавно едет от прошлой точки к новой, пока ждём следующую.
  static const Duration _poll = Duration(seconds: 4);
  late final AnimationController _carAnim =
      AnimationController(vsync: this, duration: _poll);
  LatLng? _carFrom;
  LatLng? _carTo;
  double _heading = 0;

  LatLng? get _carNow {
    final from = _carFrom;
    final to = _carTo;
    if (from == null || to == null) return to;
    final v = Curves.linear.transform(_carAnim.value);
    return LatLng(from.latitude + (to.latitude - from.latitude) * v,
        from.longitude + (to.longitude - from.longitude) * v);
  }

  void _moveCar(LatLng next) {
    final now = _carNow;
    if (now == null) {
      _carFrom = next;
      _carTo = next;
      return;
    }
    final last = _carTo!;
    if (metersBetween(last, next) < 3) return; // стоит на месте: не дёргаем
    if (metersBetween(last, next) > 1500) {
      // скачок (потеря связи): ставим сразу
      _carFrom = next;
      _carTo = next;
      _carAnim.value = 1;
      return;
    }
    _heading = bearingDeg(last, next);
    _carFrom = now;
    _carTo = next;
    _carAnim.forward(from: 0);
  }

  int _rating = 0;
  bool _reviewSent = false;
  final TextEditingController _reviewText = TextEditingController();

  LatLng get _pickup {
    final lat = AppState.instance.orderLat;
    final lon = AppState.instance.orderLon;
    return (lat != null && lon != null) ? LatLng(lat, lon) : defaultCenter;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(_poll, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _carAnim.dispose();
    _reviewText.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final status = await Api.orderStatus(widget.orderId);
      if (!mounted) return;
      setState(() {
        _status = status;
        _error = null;
      });
      final lat = status.crewLat;
      final lon = status.crewLon;
      if (lat != null && lon != null) _moveCar(LatLng(lat, lon));
      if (lat != null && lon != null && !_movedToCar) {
        _movedToCar = true;
        _map.move(LatLng(lat, lon), 15);
      }
      if (status.closed) _timer?.cancel();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 401) {
        _timer?.cancel();
        await AppState.instance.logout();
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const LoginPage()),
        );
        return;
      }
      if (e is ApiException && e.status == 404) {
        _timer?.cancel();
        await _newOrder();
        return;
      }
      setState(() => _error = e is ApiException ? e.message : t('err_network'));
    }
  }

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('cancel_q'), style: unb(16)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t('no')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t('yes')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.cancelOrder(widget.orderId);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : t('err_network'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendReview() async {
    if (_rating == 0) return;
    setState(() => _busy = true);
    try {
      await Api.review(widget.orderId, _rating, _reviewText.text.trim());
      if (mounted) setState(() => _reviewSent = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.message : t('err_network'));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _callDriver(String phone) async {
    if (phone.isEmpty) {
      await callDispatcher();
    } else {
      await launchUrl(Uri(scheme: 'tel', path: phone));
    }
  }

  Future<void> _newOrder() async {
    await AppState.instance.setActiveOrder(null);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const HomePage()),
    );
  }

  bool get _searching {
    final kind = _status?.stateKind;
    return kind == null || kind == 'new_order' || kind == 'unknown';
  }

  String _stateText(String kind) {
    const known = <String>{
      'driver_assigned',
      'car_at_place',
      'client_inside',
      'finished',
      'aborted',
    };
    return t(known.contains(kind) ? 'st_$kind' : 'st_unknown');
  }

  /// Зелёные круги расходятся от точки подачи, пока ищем машину.
  Marker _searchRings() {
    return Marker(
      point: _pickup,
      width: 220,
      height: 220,
      child: const IgnorePointer(child: PulseRings(size: 220)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final crewLat = status?.crewLat;
    final crewLon = status?.crewLon;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(initialCenter: _pickup, initialZoom: 15),
                  children: [
                    const BaseMap(),
                    MarkerLayer(markers: [
                      if (_searching) _searchRings(),
                      logoMarker(_pickup),
                    ]),
                    if (crewLat != null && crewLon != null)
                      AnimatedBuilder(
                        animation: _carAnim,
                        builder: (context, _) {
                          final car = _carNow ?? LatLng(crewLat, crewLon);
                          return MarkerLayer(markers: [
                            Marker(
                              point: car,
                              width: 56,
                              height: 56,
                              child: Center(child: CarIcon(heading: _heading, size: 48)),
                            ),
                          ]);
                        },
                      ),
                  ],
                ),
                if (status != null && !_searching)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: SafeArea(
                      bottom: false,
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 14),
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Brand.rind,
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: softShadow,
                          ),
                          child: Text(
                              status.etaMin != null
                                  ? t('eta').replaceAll('{n}', '${status.etaMin}')
                                  : '${t('order_n')}${widget.orderId}',
                              style: man(15,
                                  weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          BottomSheetPanel(children: _panel(status)),
        ],
      ),
    );
  }

  Widget _priceRow(OrderStatus? status) {
    final sum = status?.sum;
    final tariff = AppState.instance.orderTariff;
    final left = tariff.isEmpty ? t('cash') : '$tariff · ${t('cash')}';
    return Row(
      children: [
        Expanded(
          child: Text(left, style: man(15, weight: FontWeight.w600, color: Brand.grey)),
        ),
        if (sum != null && sum > 0)
          Text("${money(sum)} ${t('sum')}", style: unb(15, color: Brand.rind)),
      ],
    );
  }

  List<Widget> _routeAndPrice(OrderStatus? status) {
    final localFrom = AppState.instance.orderFrom;
    final localTo = AppState.instance.orderTo;
    final from = localFrom.isNotEmpty ? localFrom : (status?.from ?? '');
    final to = localTo.isNotEmpty ? localTo : (status?.to ?? '');
    return [
      if (from.isNotEmpty && to.isNotEmpty) ...[
        RouteRows(from: from, to: to),
        const SizedBox(height: 16),
      ],
      _priceRow(status),
    ];
  }

  Widget _errorText() {
    final error = _error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(error, style: man(14, weight: FontWeight.w600, color: Brand.danger)),
    );
  }

  List<Widget> _panel(OrderStatus? status) {
    if (status != null && status.closed) {
      return [
        Text(_stateText(status.stateKind), style: unb(18)),
        const SizedBox(height: 16),
        ..._routeAndPrice(status),
        if (status.stateKind == 'finished') ...[
          const SizedBox(height: 16),
          if (_reviewSent)
            Text(t('thanks'), style: man(15, weight: FontWeight.w700, color: Brand.rind))
          else ...[
            Text(t('rate_trip'), style: man(15, weight: FontWeight.w700)),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i',
                    iconSize: 34,
                    onPressed: () => setState(() => _rating = i),
                    icon: Icon(i <= _rating ? Icons.star : Icons.star_border,
                        color: i <= _rating ? const Color(0xFFF2A20C) : Brand.grey),
                  ),
              ],
            ),
            if (_rating > 0) ...[
              TextField(
                controller: _reviewText,
                maxLength: 500,
                style: man(15),
                decoration: InputDecoration(
                  hintText: t('review_hint'),
                  counterText: '',
                  filled: true,
                  fillColor: Brand.light,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: _busy ? null : _sendReview,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Brand.rind,
                    side: const BorderSide(color: Brand.rind),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(t('send'), style: man(15, weight: FontWeight.w700, color: Brand.rind)),
                ),
              ),
            ],
          ],
        ],
        _errorText(),
        const SizedBox(height: 16),
        PrimaryButton(text: t('new_order'), onPressed: _newOrder),
      ];
    }
    if (_searching) {
      return [
        Text(t('searching'), style: unb(18)),
        const SizedBox(height: 4),
        Text(t('searching_sub'), style: man(14, color: Brand.grey)),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            minHeight: 6,
            color: Brand.green,
            backgroundColor: Brand.light,
          ),
        ),
        const SizedBox(height: 16),
        ..._routeAndPrice(status),
        _errorText(),
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            onPressed: _busy ? null : _cancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: Brand.ink,
              side: BorderSide(color: Brand.line),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(t('cancel'), style: man(15, weight: FontWeight.w700)),
          ),
        ),
      ];
    }
    final s = status!;
    return [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_stateText(s.stateKind), style: unb(18)),
                if (s.car.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(s.car, style: man(14, color: Brand.grey)),
                ],
              ],
            ),
          ),
          if (s.carNumber.isNotEmpty)
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: Brand.ink, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(s.carNumber,
                  style: man(17, weight: FontWeight.w700).copyWith(letterSpacing: 1)),
            ),
        ],
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Brand.light,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: Brand.successBg, shape: BoxShape.circle),
              child: Icon(
                  s.driverName.isEmpty ? Icons.headset_mic_outlined : Icons.person_outline,
                  color: Brand.rind),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.driverName.isEmpty ? t('operator') : s.driverName,
                      style: man(16, weight: FontWeight.w700)),
                  Text(
                      s.driverName.isEmpty
                          ? dispatcherPhone
                          : (s.driverPhone.isEmpty
                              ? '${t('driver')} · ${t('operator')}: $dispatcherPhone'
                              : t('driver')),
                      style: man(13, weight: FontWeight.w600, color: Brand.grey)),
                ],
              ),
            ),
            Container(
              width: 52,
              height: 52,
              decoration:
                  const BoxDecoration(color: Brand.rind, shape: BoxShape.circle),
              child: IconButton(
                icon: const Icon(Icons.phone, color: Colors.white),
                tooltip: s.driverPhone.isEmpty ? t('operator') : t('driver'),
                onPressed: () => _callDriver(s.driverPhone),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      ..._routeAndPrice(s),
      _errorText(),
      const SizedBox(height: 4),
      SizedBox(
        height: 48,
        child: TextButton(
          onPressed: _busy ? null : _cancel,
          child: Text(t('cancel_order'),
              style: man(15, weight: FontWeight.w700, color: Brand.danger)),
        ),
      ),
    ];
  }
}
