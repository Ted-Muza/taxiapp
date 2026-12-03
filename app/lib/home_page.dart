import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_state.dart';
import 'login_page.dart';
import 'order_page.dart';
import 'profile_page.dart';
import 'search_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Step { pickSrc, pickDst, choose }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final MapController _map = MapController();
  late final MapFlyer _flyer = MapFlyer(_map, this);
  bool _draggedSinceLocate = false;
  final TextEditingController _landmark = TextEditingController();
  final FocusNode _landmarkFocus = FocusNode();
  double _lastInset = 0;

  _Step _step = _Step.pickSrc;
  GeoPoint? _src;
  GeoPoint? _dst;
  List<TariffQuote> _quotes = <TariffQuote>[];
  int? _tariffId;
  String _comment = '';
  bool _busy = false;
  String? _error;

  String _addr = ''; // адрес под меткой, если Такси-Мастер его знает
  Timer? _addrTimer;
  int _addrNo = 0;
  Timer? _carsTimer;
  List<CarPos> _cars = <CarPos>[];
  bool _carsLoading = false;
  bool _paused = false; // приложение свёрнуто — машины не опрашиваем

  /// Клиент начал выбирать маршрут, но не заказал: через 5 минут тишины
  /// возвращаемся на главный экран.
  static const Duration _idleLimit = Duration(minutes: 5);
  Timer? _idleTimer;
  DateTime _lastTouch = DateTime.now();
  num _bonus = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // От фокуса зависит кнопка «назад»: при открытой клавиатуре она только закрывает её.
    _landmarkFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _loadProfile();
    _carsTimer = Timer.periodic(const Duration(seconds: 2), (_) => _loadCars());
  }

  @override
  void dispose() {
    _addrTimer?.cancel();
    _carsTimer?.cancel();
    _idleTimer?.cancel();
    _posSub?.cancel();
    _flyer.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _landmark.dispose();
    _landmarkFocus.dispose();
    super.dispose();
  }

  /// Бонусы и заказ, который уже идёт (например, принят оператором по телефону).
  Future<void> _loadProfile() async {
    try {
      final active = await Api.activeOrder();
      if (active != null) {
        await AppState.instance.setOrderInfo('', '', '', defaultCenter.latitude, defaultCenter.longitude);
        await AppState.instance.setActiveOrder(active);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => OrderPage(orderId: active)),
        );
        return;
      }
      final me = await Api.me();
      if (mounted) setState(() => _bonus = me.bonus);
      try {
        AppState.instance.saved = await Api.savedAddresses();
      } catch (_) {
        // любимые адреса не обязательны для заказа
      }
    } catch (e) {
      if (e is ApiException && e.status == 401) _logout();
    }
  }

  Future<void> _loadCars() async {
    if (_step != _Step.pickSrc || !mounted || _paused || _carsLoading) return;
    _carsLoading = true;
    try {
      final c = _map.camera.center;
      final cars = await Api.cars(c.latitude, c.longitude);
      if (mounted) setState(() => _cars = cars);
    } catch (_) {
      // машины на карте — украшение, без них экран работает
    } finally {
      _carsLoading = false;
    }
  }

  /// Ставит карту на место, где находится клиент.
  /// Последняя точка от GPS, пока приложение открыто (для синей точки и кнопки).
  Position? _fix;
  StreamSubscription<Position>? _posSub;
  int _locateNo = 0;
  bool _locating = false;
  int _gpsFails = 0; // сколько раз подряд кнопка «моё место» не нашла место

  /// Следим за GPS, пока экран открыт: кнопка «моё место» тогда срабатывает сразу
  /// и по свежей точке, а не по старой из кеша телефона.
  void _watchPosition() {
    if (_posSub != null) return;
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high, distanceFilter: 5),
    ).listen((p) {
      if (mounted) setState(() => _fix = p);
    }, onError: (Object _) {
      _posSub?.cancel();
      _posSub = null;
    });
  }

  void _gpsMessage(String key, [Future<bool> Function()? open]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t(key)),
      behavior: SnackBarBehavior.floating,
      action: open == null
          ? null
          : SnackBarAction(label: t('turn_on'), onPressed: () => open()),
    ));
  }

  /// Кнопка «моё место» и первый запуск.
  /// Раньше: при выключенном GPS или без разрешения кнопка молча ничего не делала;
  /// сначала летели к старой точке из кеша (могла быть из другого района), а свежую
  /// ждали «высокой точности» до 10 с и в помещении часто не дожидались;
  /// на шаге выбора «куда» кнопки не было вовсе.
  Future<void> _locate({bool byUser = false}) async {
    final no = ++_locateNo;
    _flyer.stop();
    _draggedSinceLocate = false;
    if (byUser && mounted) setState(() => _locating = true);
    try {
      await _locateInner(no, byUser);
    } finally {
      if (mounted && no == _locateNo && _locating) setState(() => _locating = false);
    }
  }

  Future<void> _locateInner(int no, bool byUser) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (byUser) _gpsFail('gps_off', Geolocator.openLocationSettings);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      // Дважды отказав, Android больше не показывает окно разрешения и отвечает
      // просто «denied» — раньше кнопка тогда молча ничего не делала.
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (byUser) _gpsFail('gps_denied', Geolocator.openAppSettings);
        return;
      }
      _watchPosition();

      bool canMove() =>
          mounted && no == _locateNo && !_draggedSinceLocate && _step != _Step.choose;
      Future<bool> fly(Position p) =>
          _flyer.flyTo(LatLng(p.latitude, p.longitude), 16);
      bool fresh(Position p, Duration age) =>
          DateTime.now().difference(p.timestamp).abs() < age;

      // 1) свежая точка от слежения — сразу туда, и всё
      final f = _fix;
      if (f != null && fresh(f, const Duration(seconds: 30))) {
        if (canMove() && await fly(f)) _afterLocate();
        return;
      }
      // 2) точка из кеша телефона — только если она недавняя
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && fresh(last, const Duration(minutes: 10)) && canMove()) {
        await fly(last);
      }
      // 3) уточняем: сначала быстрая точка по сети/GPS, без долгого ожидания спутников
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 6)),
        );
      } catch (_) {
        pos = _fix ?? last; // не успели — берём что есть
      }
      if (pos == null) {
        // ещё ждём слежение до 10 с: в помещении первая точка бывает не сразу
        final first = _fix;
        if (first != null) {
          pos = first;
        } else {
          try {
            pos = await Geolocator.getPositionStream(
              locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
            ).first.timeout(const Duration(seconds: 10));
          } catch (_) {}
        }
      }
      if (pos == null) {
        if (byUser && no == _locateNo) _gpsFail('gps_no_fix', Geolocator.openAppSettings);
        return;
      }
      if (!canMove()) return;
      if (await fly(pos)) _afterLocate();
    } catch (_) {
      if (byUser && no == _locateNo) _gpsFail('gps_no_fix', Geolocator.openAppSettings);
    }
  }

  /// Неудача кнопки «моё место». Первый раз — короткая подсказка,
  /// со второго раза подряд — окно с выходом: написать адрес самому или позвонить.
  void _gpsFail(String key, Future<bool> Function() open) {
    _gpsFails++;
    if (_gpsFails >= 2) {
      _gpsHelp(key, open);
    } else {
      _gpsMessage(key, open);
    }
  }

  Future<void> _gpsHelp(String key, Future<bool> Function() open) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.location_off_outlined, size: 40, color: Brand.danger),
              const SizedBox(height: 10),
              Text(t('gps_help_title'), textAlign: TextAlign.center, style: unb(17)),
              const SizedBox(height: 8),
              Text(t(key), textAlign: TextAlign.center,
                  style: man(14, weight: FontWeight.w600, color: Brand.grey)),
              const SizedBox(height: 6),
              Text(t('gps_help_text'), textAlign: TextAlign.center,
                  style: man(14, color: Brand.grey)),
              const SizedBox(height: 18),
              PrimaryButton(
                  text: t('gps_type_address'),
                  onPressed: () => Navigator.of(ctx).pop('type')),
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(ctx).pop('call'),
                  icon: Icon(Icons.phone_in_talk_outlined,
                      color: Brand.dark ? Brand.green : Brand.rind),
                  label: Text(t('gps_call_support'),
                      style: man(15,
                          weight: FontWeight.w700,
                          color: Brand.dark ? Brand.green : Brand.rind)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Brand.dark ? Brand.green : Brand.rind, width: 2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('settings'),
                child: Text(t('gps_open_settings'),
                    style: man(14, weight: FontWeight.w700, color: Brand.grey)),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'type':
        await _typePickup();
      case 'call':
        await launchUrl(Uri(scheme: 'tel', path: dispatcherPhone));
      case 'settings':
        await open();
    }
  }

  /// Место подачи пишем сами: ищем адрес и ставим туда карту.
  Future<void> _typePickup() async {
    hideKeyboard();
    final result = await Navigator.of(context).push<SearchResult>(
      MaterialPageRoute<SearchResult>(
        builder: (_) => SearchPage(
          pickupTitle: '',
          title: t('where_from'),
          showPickup: false,
          allowMap: false,
        ),
      ),
    );
    _keepKeyboardClosed();
    final a = result?.address;
    if (a == null || !mounted || _step != _Step.pickSrc) return;
    _locateNo++; // запоздалый GPS не утащит карту с выбранного адреса
    _draggedSinceLocate = true;
    setState(() => _addr = a.title);
    await _flyer.flyTo(LatLng(a.lat, a.lon), 16);
    _loadCars();
  }

  void _afterLocate() {
    _gpsFails = 0;
    if (!mounted) return;
    _scheduleAddress();
    _loadCars();
  }


  void _scheduleAddress() {
    if (_step == _Step.choose) return;
    _addrTimer?.cancel();
    _addrTimer = Timer(const Duration(milliseconds: 700), () async {
      final no = ++_addrNo; // старый ответ не должен затереть новый адрес
      String title = '';
      try {
        final c = _map.camera.center;
        title = await Api.reverse(c.latitude, c.longitude);
      } catch (_) {
        // без адреса работаем по координатам
      }
      if (mounted && no == _addrNo && title != _addr) setState(() => _addr = title);
    });
  }

  GeoPoint _centerPoint() {
    final c = _map.camera.center;
    final mark = _landmark.text.trim();
    final text = mark.isEmpty ? _addr : (_addr.isEmpty ? mark : '$_addr ($mark)');
    return GeoPoint(c.latitude, c.longitude, text);
  }

  /// «Qayerga boramiz?»: запоминаем подачу и открываем поиск адреса.
  Future<void> _openSearch() async {
    final src = _centerPoint();
    hideKeyboard();
    final result = await Navigator.of(context).push<SearchResult>(
      MaterialPageRoute<SearchResult>(
        builder: (_) => SearchPage(
            pickupTitle: src.text.isEmpty ? t('pickup_default') : src.text),
      ),
    );
    _keepKeyboardClosed();
    if (result == null || !mounted) return;
    final picked = result.address;
    if (picked != null) {
      setState(() {
        _src = src;
        _landmark.clear();
      });
      await _setDestination(GeoPoint(picked.lat, picked.lon, picked.title));
      return;
    }
    setState(() {
      _src = src;
      _landmark.clear();
      _addr = '';
      _error = null;
      _step = _Step.pickDst;
    });
    _scheduleAddress();
    _touch();
  }

  Future<void> _setDestination(GeoPoint dst) async {
    final src = _src;
    if (src == null) return;
    setState(() {
      _dst = dst;
      _landmark.clear();
      _busy = true;
      _error = null;
    });
    try {
      final quotes = await Api.quote(src, dst);
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _tariffId = quotes.isEmpty ? null : quotes.first.tariffId;
        _step = _Step.choose;
        _busy = false;
      });
      _touch();
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
            [LatLng(src.lat, src.lon), LatLng(dst.lat, dst.lon)]),
        padding: const EdgeInsets.all(80),
        maxZoom: 16,
      ));
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _confirmDst() => _setDestination(_centerPoint());

  Future<void> _openMenu() async {
    hideKeyboard();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
    _keepKeyboardClosed();
    if (mounted) setState(() {}); // язык могли сменить в настройках
  }

  /// После возврата с другого экрана Flutter возвращает фокус полю «Mo'ljal»,
  /// и клавиатура выскакивала сама. Снимаем фокус сразу и после отрисовки.
  void _keepKeyboardClosed() {
    _landmarkFocus.unfocus();
    hideKeyboard();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _landmarkFocus.unfocus();
    });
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
      await AppState.instance.addRecent(dst.text, dst.lat, dst.lon);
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

  /// Перезапускает отсчёт 5 минут; на главном экране отсчёт не нужен.
  void _touch() {
    _lastTouch = DateTime.now();
    _idleTimer?.cancel();
    if (_step == _Step.pickSrc) return;
    _idleTimer = Timer(_idleLimit, _resetToStart);
  }

  /// Клавиатуру закрыли кнопкой самой клавиатуры или системным «назад»:
  /// снимаем и фокус, иначе следующее «назад» ушло бы впустую.
  @override
  void didChangeMetrics() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final inset = views.first.viewInsets.bottom;
    if (_lastInset > 0 && inset == 0 && _landmarkFocus.hasFocus) {
      _landmarkFocus.unfocus();
    }
    _lastInset = inset;
  }

  /// В фоне таймер может не сработать: проверяем при возвращении в приложение.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    // GPS в фоне не держим — бережём батарею
    if (_paused) {
      _posSub?.cancel();
      _posSub = null;
    }
    if (state == AppLifecycleState.resumed) {
      _loadCars();
      if (_fix != null) _watchPosition();
    }
    if (state == AppLifecycleState.resumed &&
        _step != _Step.pickSrc &&
        DateTime.now().difference(_lastTouch) >= _idleLimit) {
      _resetToStart();
    }
  }

  void _resetToStart() {
    if (!mounted || _busy) return;
    setState(() {
      _step = _Step.pickSrc;
      _src = null;
      _dst = null;
      _quotes = <TariffQuote>[];
      _tariffId = null;
      _comment = '';
      _error = null;
      _addr = '';
      _landmark.clear();
    });
    _locate();
    _scheduleAddress();
    _loadCars();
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
      _addr = '';
    });
    _scheduleAddress();
    _touch();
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
    // пока выбираем «куда», пин стоит в центре экрана — второй не рисуем
    if (dst != null && _step == _Step.choose) {
      markers.add(destinationMarker(LatLng(dst.lat, dst.lon)));
    }
    if (src != null && _step != _Step.pickSrc) markers.add(logoMarker(LatLng(src.lat, src.lon)));
    final me = _fix;
    if (me != null) markers.insert(0, myLocationMarker(LatLng(me.latitude, me.longitude)));
    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final picking = _step != _Step.choose;
    // Кнопка «назад» телефона: сначала шаг назад, и только с главного — выход.
    // При открытой клавиатуре «назад» сначала только закрывает её.
    final typing = _landmarkFocus.hasFocus;
    return PopScope(
      canPop: _step == _Step.pickSrc && !typing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_landmarkFocus.hasFocus) {
          _landmarkFocus.unfocus();
          return;
        }
        if (!_busy) _back();
      },
      child: Listener(
        onPointerDown: (_) {
          _flyer.stop();
          _touch();
        },
        child: _scaffold(picking),
      ),
    );
  }

  Widget _scaffold(bool picking) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Касание карты закрывает клавиатуру.
                Listener(
                  onPointerDown: (_) {
                    if (_landmarkFocus.hasFocus) _landmarkFocus.unfocus();
                  },
                  child: FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    interactionOptions: noRotate,
                    minZoom: mapMinZoom,
                    maxZoom: mapMaxZoom,
                    initialCenter: defaultCenter,
                    initialZoom: 15,
                    onMapReady: () {
                      _locate();
                      _scheduleAddress();
                      _loadCars();
                    },
                    onPositionChanged: (camera, hasGesture) {
                      if (hasGesture) {
                        _draggedSinceLocate = true;
                        _scheduleAddress();
                      }
                    },
                  ),
                  children: [
                    const BaseMap(),
                    if (_step == _Step.pickSrc) LiveCarsLayer(cars: _cars),
                    MarkerLayer(markers: _markers()),
                  ],
                ),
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
                  // точка пина «Manzil» стоит ровно в центре карты
                  IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, -(DestinationPin.height / 2 - 5)),
                      child: const DestinationPin(),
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
                                  const BrandWordmark(size: 13),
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
                          if (_bonus > 0 && _step == _Step.pickSrc) ...[
                            Container(
                              height: 48,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: softShadow,
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.card_giftcard,
                                      size: 18, color: Brand.green),
                                  const SizedBox(width: 6),
                                  // Плашка всегда белая, поэтому и текст всегда тёмный
                                  // (в тёмной теме Brand.ink белый и текст пропадал).
                                  Text('${money(_bonus)} ${t('bonus')}',
                                      style: man(13,
                                          weight: FontWeight.w700,
                                          color: const Color(0xFF101413))),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          MapButton(
                            icon: Icons.person_outline,
                            tooltip: t('menu'),
                            onPressed: _openMenu,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_step != _Step.choose)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: MapButton(
                      icon: Icons.my_location,
                      tooltip: t('my_location'),
                      onPressed: () => _locate(byUser: true),
                      busy: _locating,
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
      focusNode: _landmarkFocus,
      textInputAction: TextInputAction.done,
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
        Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Brand.green, width: 3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(_addr.isEmpty ? t('pickup_here') : _addr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: man(14, weight: FontWeight.w600, color: Brand.grey)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _landmarkField(),
        const SizedBox(height: 12),
        _errorText(),
        SizedBox(
          height: 60,
          child: FilledButton(
            onPressed: _openSearch,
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
                Icon(Icons.chevron_right, color: Brand.grey),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      Text(t('where_to'), style: unb(18)),
      const SizedBox(height: 4),
      Text(_addr.isEmpty ? t('move_map') : _addr,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: man(13, color: Brand.grey)),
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
    if (q.car == 'spark' || q.car == 'cobalt' || q.car == 'box') {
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
            side: BorderSide(color: Brand.line),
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
