import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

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

class _OrderPageState extends State<OrderPage> {
  final MapController _map = MapController();
  Timer? _timer;
  OrderStatus? _status;
  String? _error;
  bool _busy = false;
  bool _movedToCar = false;

  LatLng get _pickup {
    final lat = AppState.instance.orderLat;
    final lon = AppState.instance.orderLon;
    return (lat != null && lon != null) ? LatLng(lat, lon) : defaultCenter;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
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

  /// Круги поиска вокруг точки подачи.
  Marker _searchRings() {
    Widget ring(double size, int alpha) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Brand.green.withAlpha(alpha),
            shape: BoxShape.circle,
          ),
        );
    return Marker(
      point: _pickup,
      width: 220,
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [ring(220, 20), ring(144, 30), ring(76, 50)],
      ),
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
                    mapTiles(),
                    MarkerLayer(markers: [
                      if (_searching) _searchRings(),
                      logoMarker(_pickup),
                      if (crewLat != null && crewLon != null)
                        Marker(
                          point: LatLng(crewLat, crewLon),
                          width: 52,
                          height: 52,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Brand.rind,
                              shape: BoxShape.circle,
                              boxShadow: softShadow,
                            ),
                            child: const Icon(Icons.local_taxi,
                                size: 30, color: Colors.white),
                          ),
                        ),
                    ]),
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
                          child: Text('${t('order_n')}${widget.orderId}',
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
    final from = AppState.instance.orderFrom;
    final to = AppState.instance.orderTo;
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
          child: const LinearProgressIndicator(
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
              side: const BorderSide(color: Brand.line),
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
              decoration: const BoxDecoration(
                  color: Brand.successBg, shape: BoxShape.circle),
              child: const Icon(Icons.headset_mic_outlined, color: Brand.rind),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('operator'), style: man(16, weight: FontWeight.w700)),
                  Text(dispatcherPhone,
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
                tooltip: t('operator'),
                onPressed: callDispatcher,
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
