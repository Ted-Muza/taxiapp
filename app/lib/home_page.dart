import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'app_state.dart';
import 'login_page.dart';
import 'order_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Step { pickSrc, pickDst, choose }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MapController _map = MapController();
  final TextEditingController _landmark = TextEditingController();

  _Step _step = _Step.pickSrc;
  GeoPoint? _src;
  GeoPoint? _dst;
  List<TariffQuote> _quotes = <TariffQuote>[];
  int? _tariffId;
  String _comment = '';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _landmark.dispose();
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

  TariffQuote? get _selected {
    for (final q in _quotes) {
      if (q.tariffId == _tariffId) return q;
    }
    return null;
  }

  Future<void> _order() async {
    final tariff = _selected;
    final src = _src;
    final dst = _dst;
    if (tariff == null || src == null || dst == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await Api.createOrder(src, dst, tariff.tariffId, _comment);
      await AppState.instance.setOrderInfo(
        src.text.isEmpty ? t('pickup_default') : src.text,
        dst.text.isEmpty ? t('dest_default') : dst.text,
        tariff.name,
        src.lat,
        src.lon,
      );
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

  Future<void> _editComment() async {
    final controller = TextEditingController(text: _comment);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('comment'), style: unb(16)),
        content: TextField(
          controller: controller,
          maxLength: 300,
          maxLines: 3,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(t('back')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    if (result != null && mounted) setState(() => _comment = result);
  }

  List<Marker> _markers() {
    final markers = <Marker>[];
    final src = _src;
    final dst = _dst;
    if (dst != null) markers.add(destinationMarker(LatLng(dst.lat, dst.lon)));
    if (src != null) markers.add(logoMarker(LatLng(src.lat, src.lon)));
    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final picking = _step != _Step.choose;
    return Scaffold(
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
                    mapTiles(),
                    MarkerLayer(markers: _markers()),
                  ],
                ),
                if (_step == _Step.pickSrc)
                  // точка метки стоит ровно в центре карты
                  IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, -(LogoPin.height / 2 - 5)),
                      child: const LogoPin(),
                    ),
                  ),
                if (_step == _Step.pickDst)
                  IgnorePointer(
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Brand.rind,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: softShadow,
                      ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        children: [
                          if (_step == _Step.pickSrc)
                            Container(
                              height: 48,
                              padding: const EdgeInsets.only(left: 4, right: 16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: softShadow,
                              ),
                              child: Row(
                                children: [
                                  const LogoBadge(size: 40),
                                  const SizedBox(width: 8),
                                  Text(t('brand'), style: unb(13, color: Brand.rind)),
                                ],
                              ),
                            )
                          else
                            MapButton(
                              icon: Icons.arrow_back,
                              tooltip: t('back'),
                              onPressed: _busy ? null : _back,
                            ),
                          const Spacer(),
                          MapButton(
                            icon: Icons.logout,
                            tooltip: t('logout'),
                            onPressed: _logout,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          BottomSheetPanel(children: picking ? _pickPanel() : _choosePanel()),
        ],
      ),
    );
  }

  Widget _errorText() {
    final error = _error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(error, style: man(14, weight: FontWeight.w600, color: Brand.danger)),
    );
  }

  Widget _landmarkField() {
    return TextField(
      controller: _landmark,
      maxLength: 200,
      style: man(15, weight: FontWeight.w600),
      decoration: InputDecoration(
        hintText: t('landmark'),
        counterText: '',
        filled: true,
        fillColor: Brand.light,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }

  List<Widget> _pickPanel() {
    if (_step == _Step.pickSrc) {
      return [
        Text(t('pickup_here'), style: man(14, weight: FontWeight.w600, color: Brand.grey)),
        const SizedBox(height: 12),
        _landmarkField(),
        const SizedBox(height: 12),
        _errorText(),
        SizedBox(
          height: 60,
          child: FilledButton(
            onPressed: _confirmSrc,
            style: FilledButton.styleFrom(
              backgroundColor: Brand.light,
              foregroundColor: Brand.ink,
              alignment: Alignment.centerLeft,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: Row(
              children: [
                Image.asset('assets/logo.png', width: 26),
                const SizedBox(width: 12),
                Expanded(child: Text(t('where_to'), style: unb(15))),
                const Icon(Icons.chevron_right, color: Brand.grey),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      Text(t('where_to'), style: unb(18)),
      const SizedBox(height: 4),
      Text(t('move_map'), style: man(13, color: Brand.grey)),
      const SizedBox(height: 12),
      _landmarkField(),
      const SizedBox(height: 12),
      _errorText(),
      PrimaryButton(text: t('to_here'), onPressed: _confirmDst, busy: _busy),
    ];
  }

  Widget _tariffCard(TariffQuote q) {
    final selected = q.tariffId == _tariffId;
    final bg = selected ? Brand.successBg : Brand.light;
    final sum = q.sum;
    Widget car;
    if (q.car == 'spark' || q.car == 'cobalt') {
      car = Image.asset('assets/${q.car}.png', height: 44);
    } else if (q.car == 'labo') {
      // у картинки белый фон — умножаем на цвет карточки, чтобы он слился
      car = Image.asset('assets/labo.png',
          height: 42, color: bg, colorBlendMode: BlendMode.multiply);
    } else {
      car = const Icon(Icons.local_taxi, size: 40, color: Brand.rind);
    }
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() => _tariffId = q.tariffId),
        child: Container(
          width: 118,
          height: 136,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? Brand.rind : Brand.line,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 46, child: Align(alignment: Alignment.centerLeft, child: car)),
              const Spacer(),
              Text(q.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: man(14, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(sum == null ? '—' : money(sum), style: unb(14, color: Brand.rind)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(IconData icon, String text, VoidCallback? onTap) {
    return Expanded(
      child: SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: Brand.ink,
            disabledForegroundColor: Brand.ink,
            side: const BorderSide(color: Brand.line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: Icon(icon, size: 18),
          label: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: man(14, weight: FontWeight.w700)),
        ),
      ),
    );
  }

  List<Widget> _choosePanel() {
    final selected = _selected;
    final sum = selected?.sum;
    return [
      Text(t('choose_tariff'), style: unb(17)),
      const SizedBox(height: 12),
      if (_quotes.isEmpty)
        Text(t('no_tariffs'), style: man(15))
      else
        SizedBox(
          height: 136,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _quotes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _tariffCard(_quotes[i]),
          ),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          _option(Icons.payments_outlined, t('cash'), null),
          const SizedBox(width: 8),
          _option(
            _comment.isEmpty ? Icons.chat_bubble_outline : Icons.chat_bubble,
            t('note'),
            _editComment,
          ),
        ],
      ),
      const SizedBox(height: 12),
      _errorText(),
      PrimaryButton(
        text: t('order'),
        trailing: sum == null ? null : "${money(sum)} ${t('sum')}",
        onPressed: selected == null ? null : _order,
        busy: _busy,
      ),
    ];
  }
}
