import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Выбор точки на карте: клиент двигает карту под меткой и нажимает «Tayyor».
/// Возвращает AddressItem или null, если нажали «назад».
class MapPickPage extends StatefulWidget {
  const MapPickPage({super.key, this.title, this.start});
  final String? title;
  final LatLng? start;

  @override
  State<MapPickPage> createState() => _MapPickPageState();
}

class _MapPickPageState extends State<MapPickPage> {
  final MapController _map = MapController();
  Timer? _addrTimer;
  String _addr = '';
  bool _loading = false;

  @override
  void dispose() {
    _addrTimer?.cancel();
    super.dispose();
  }

  int _addrNo = 0;

  void _schedule() {
    _addrTimer?.cancel();
    // Пока карту тянут, перерисовываем экран один раз, а не на каждом кадре.
    if (!_loading) setState(() => _loading = true);
    _addrTimer = Timer(const Duration(milliseconds: 600), () async {
      final no = ++_addrNo;
      final c = _map.camera.center;
      String title = '';
      try {
        title = await Api.reverse(c.latitude, c.longitude);
      } catch (_) {
        // адрес не обязателен: точку отправим координатами
      }
      if (mounted && no == _addrNo) {
        setState(() {
          _addr = title;
          _loading = false;
        });
      }
    });
  }

  void _done() {
    final c = _map.camera.center;
    final title = _addr.isNotEmpty
        ? _addr
        : '${c.latitude.toStringAsFixed(5)}, ${c.longitude.toStringAsFixed(5)}';
    Navigator.of(context).pop(AddressItem(title, '', c.latitude, c.longitude));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    interactionOptions: noRotate,
                    minZoom: mapMinZoom,
                    maxZoom: mapMaxZoom,
                    initialCenter: widget.start ?? defaultCenter,
                    initialZoom: 16,
                    onMapReady: _schedule,
                    onPositionChanged: (camera, hasGesture) {
                      if (hasGesture) _schedule();
                    },
                  ),
                  children: const [BaseMap()],
                ),
                IgnorePointer(
                  child: Transform.translate(
                    offset: const Offset(0, -(LogoPin.height / 2 - 5)),
                    child: const LogoPin(),
                  ),
                ),
                Positioned(
                  left: 16,
                  top: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: MapButton(
                        icon: Icons.arrow_back,
                        tooltip: t('back'),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          BottomSheetPanel(children: [
            Text(widget.title ?? t('pick_on_map'), style: unb(17)),
            const SizedBox(height: 6),
            Text(
              _loading ? '…' : (_addr.isEmpty ? t('move_map') : _addr),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: man(14, color: Brand.grey),
            ),
            const SizedBox(height: 14),
            PrimaryButton(text: t('ready'), onPressed: _loading ? null : _done),
          ]),
        ],
      ),
    );
  }
}
