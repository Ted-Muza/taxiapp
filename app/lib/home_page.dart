import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'app_state.dart';
import 'login_page.dart';
import 'order_page.dart';
import 'strings.dart';

/// Центр карты при первом запуске — Бука.
const LatLng defaultCenter = LatLng(40.8118, 69.2055);
const String tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String tileUserAgent = 'uz.taxi.client';

enum _Step { pickSrc, pickDst, choose }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MapController _map = MapController();
  final TextEditingController _landmark = TextEditingController();
  final TextEditingController _comment = TextEditingController();

  _Step _step = _Step.pickSrc;
  GeoPoint? _src;
  GeoPoint? _dst;
  List<TariffQuote> _quotes = <TariffQuote>[];
  int? _tariffId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _landmark.dispose();
    _comment.dispose();
    super.dispose();
  }

  GeoPoint _centerPoint() {
    final c = _map.camera.center;
    return GeoPoint(c.latitude, c.longitude, _landmark.text.trim());
  }

  void _confirmSrc() {
    setState(() {
      _src = _centerPoint();
      _landmark.clear();
      _error = null;
      _step = _Step.pickDst;
    });
  }

  Future<void> _confirmDst() async {
    final dst = _centerPoint();
    setState(() {
      _dst = dst;
      _landmark.clear();
      _busy = true;
      _error = null;
    });
    try {
      final quotes = await Api.quote(_src!, dst);
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _tariffId = quotes.isEmpty ? null : quotes.first.tariffId;
        _step = _Step.choose;
        _busy = false;
      });
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _order() async {
    final tariffId = _tariffId;
    if (tariffId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await Api.createOrder(_src!, _dst!, tariffId, _comment.text.trim());
      await AppState.instance.setActiveOrder(id);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => OrderPage(orderId: id)),
      );
    } catch (e) {
      _fail(e);
    }
  }

  void _fail(Object e) {
    if (!mounted) return;
    if (e is ApiException && e.status == 401) {
      _logout();
      return;
    }
    setState(() {
      _busy = false;
      _error = e is ApiException ? e.message : t('err_network');
    });
  }

  void _back() {
    setState(() {
      _error = null;
      if (_step == _Step.choose) {
        _step = _Step.pickDst;
        _dst = null;
      } else if (_step == _Step.pickDst) {
        _step = _Step.pickSrc;
        _src = null;
      }
    });
  }

  Future<void> _logout() async {
    await AppState.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginPage()),
    );
  }

  List<Marker> _markers() {
    final markers = <Marker>[];
    final src = _src;
    final dst = _dst;
    if (src != null) {
      markers.add(Marker(
        point: LatLng(src.lat, src.lon),
        width: 40,
        height: 40,
        child: const Icon(Icons.trip_origin, color: Colors.green, size: 30),
      ));
    }
    if (dst != null) {
      markers.add(Marker(
        point: LatLng(dst.lat, dst.lon),
        width: 40,
        height: 40,
        child: const Icon(Icons.flag, color: Colors.red, size: 30),
      ));
    }
    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final picking = _step != _Step.choose;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('title')),
        leading: _step == _Step.pickSrc
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: t('back'),
                onPressed: _busy ? null : _back,
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: t('logout'),
            onPressed: _logout,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                FlutterMap(
                  mapController: _map,
                  options: const MapOptions(
                    initialCenter: defaultCenter,
                    initialZoom: 15,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: tileUrl,
                      userAgentPackageName: tileUserAgent,
                    ),
                    MarkerLayer(markers: _markers()),
                  ],
                ),
                if (picking)
                  // остриё метки смотрит точно в центр карты
                  IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 44),
                      child: Icon(
                        Icons.location_on,
                        size: 44,
                        color: _step == _Step.pickSrc ? Colors.green : Colors.red,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: picking ? _pickPanel(context) : _choosePanel(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorText(BuildContext context) {
    final error = _error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    );
  }

  Widget _pickPanel(BuildContext context) {
    final isSrc = _step == _Step.pickSrc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t(isSrc ? 'where_from' : 'where_to'),
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(t('move_map'), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(
          controller: _landmark,
          maxLength: 200,
          decoration: InputDecoration(
            labelText: t('landmark'),
            counterText: '',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        _errorText(context),
        FilledButton(
          onPressed: _busy ? null : (isSrc ? _confirmSrc : _confirmDst),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(t(isSrc ? 'from_here' : 'to_here')),
          ),
        ),
      ],
    );
  }

  Widget _choosePanel(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t('choose_tariff'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (_quotes.isEmpty) Text(t('no_tariffs')),
        for (final q in _quotes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(q.tariffId == _tariffId
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked),
            title: Text(q.name),
            trailing: Text(
              q.sum == null ? '' : '${q.sum!.round()} ${t('sum')}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            onTap: () => setState(() => _tariffId = q.tariffId),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _comment,
          maxLength: 300,
          decoration: InputDecoration(
            labelText: t('comment'),
            counterText: '',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        _errorText(context),
        FilledButton(
          onPressed: (_busy || _tariffId == null) ? null : _order,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(t('order')),
          ),
        ),
      ],
    );
  }
}
