import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'app_state.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'strings.dart';

/// Экран заказа: статус, машина на карте, отмена.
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
  bool _mapMoved = false;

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
      if (lat != null && lon != null && !_mapMoved) {
        _mapMoved = true;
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
        // заказа больше нет — возвращаемся к новому заказу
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
        title: Text(t('cancel_q')),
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

  String _stateText(String kind) {
    const known = <String>{
      'new_order',
      'driver_assigned',
      'car_at_place',
      'client_inside',
      'finished',
      'aborted',
    };
    return t(known.contains(kind) ? 'st_$kind' : 'st_unknown');
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final crewLat = status?.crewLat;
    final crewLon = status?.crewLon;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: Text('${t('order_n')}${widget.orderId}')),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              mapController: _map,
              options: const MapOptions(
                initialCenter: defaultCenter,
                initialZoom: 14,
              ),
              children: [
                TileLayer(
                  urlTemplate: tileUrl,
                  userAgentPackageName: tileUserAgent,
                ),
                if (crewLat != null && crewLon != null)
                  MarkerLayer(markers: [
                    Marker(
                      point: LatLng(crewLat, crewLon),
                      width: 44,
                      height: 44,
                      child: const Icon(Icons.local_taxi, size: 36, color: Colors.black87),
                    ),
                  ]),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    status == null ? t('st_unknown') : _stateText(status.stateKind),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (status != null && status.car.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('${t('car')}: ${status.car}  ${status.carNumber}'),
                  ],
                  if (status?.sum != null) ...[
                    const SizedBox(height: 4),
                    Text('${t('price')}: ${status!.sum!.round()} ${t('sum')}'),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error,
                        style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 16),
                  if (status != null && status.closed)
                    FilledButton(
                      onPressed: _newOrder,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(t('new_order')),
                      ),
                    )
                  else
                    OutlinedButton(
                      onPressed: _busy ? null : _cancel,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(t('cancel')),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
