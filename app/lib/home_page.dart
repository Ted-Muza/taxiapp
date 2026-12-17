import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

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
  List<LatLng> _route = const <LatLng>[];
  // Правка точки нажатием на её значок: что было до правки (для «назад»).
  GeoPoint? _editSrcOld; // меняем A, B остаётся
  GeoPoint? _editDstKeep;
  GeoPoint? _editDstOld; // меняем B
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
  Completer<Position>? _fixWaiter;
  int _locateNo = 0;
  bool _locating = false;

  /// Один постоянный поток GPS, пока экран открыт: точка приходит каждые ~2 с,
  /// даже если телефон стоит на месте. Кнопка просто берёт последнюю.
  /// Раньше кнопка каждый раз заново спрашивала GPS (getCurrentPosition) параллельно
  /// с потоком — на части телефонов второй запрос зависал, и после первого раза
  /// кнопка «переставала работать».
  void _watchPosition() {
    if (_posSub != null) return;
    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 2),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 0);
    _posSub = Geolocator.getPositionStream(locationSettings: settings).listen((p) {
      _fix = p;
      final w = _fixWaiter;
      if (w != null && !w.isCompleted) w.complete(p);
      _fixWaiter = null;
      if (mounted) setState(() {});
    }, onError: (Object _) {
      _posSub?.cancel();
      _posSub = null;
    }, cancelOnError: true);
  }

  /// Гасим инерцию карты после свайпа: любой move() от контроллера её прерывает.
  /// Сдвиг на миллиметр не заметен глазу.
  void _stopFling() {
    final c = _map.camera;
    _map.move(LatLng(c.center.latitude + 1e-9, c.center.longitude), c.zoom);
  }

  /// Разрешение есть и GPS включён? Если нет — сразу открываем нужные настройки,
  /// без всплывающих сообщений.
  Future<bool> _gpsReady(bool byUser) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (byUser) await Geolocator.openLocationSettings();
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever ||
        (permission == LocationPermission.denied && byUser)) {
      // Android больше не показывает окно — ведём прямо в настройки приложения
      if (byUser && permission == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
      }
      return false;
    }
    return permission != LocationPermission.denied;
  }

  /// Кнопка «моё место» и первый запуск.
  Future<void> _locate({bool byUser = false}) async {
    final no = ++_locateNo;
    _flyer.stop();
    _draggedSinceLocate = false;
    if (byUser) _stopFling();
    try {
      if (!await _gpsReady(byUser)) return;
      _watchPosition();
      bool canMove() =>
          mounted && no == _locateNo && !_draggedSinceLocate && _step != _Step.choose;

      var pos = _fix;
      if (pos == null) {
        // GPS только включился: летим к последней известной точке и ждём первую свежую
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && canMove()) {
          await _flyer.flyTo(LatLng(last.latitude, last.longitude), 16);
        }
        if (byUser && mounted) setState(() => _locating = true);
        final w = _fixWaiter ??= Completer<Position>();
        try {
          pos = await w.future.timeout(const Duration(seconds: 15));
        } catch (_) {
          pos = _fix;
        }
      }
      if (pos == null || !canMove()) return;
      if (await _flyer.flyTo(LatLng(pos.latitude, pos.longitude), 16)) _afterLocate();
    } catch (_) {
      // геолокация недоступна — клиент двигает карту сам
    } finally {
      if (mounted && no == _locateNo && _locating) setState(() => _locating = false);
    }
  }

  void _afterLocate() {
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
      _route = const <LatLng>[];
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
      _fitRoute([LatLng(src.lat, src.lon), LatLng(dst.lat, dst.lon)]);
      _loadRoute(src, dst);
    } catch (e) {
      _fail(e);
    }
  }

  void _fitRoute(List<LatLng> pts) {
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(pts),
      padding: const EdgeInsets.all(80),
      maxZoom: 16,
    ));
  }

  /// Маршрут по дорогам; рисуется анимацией, если клиент всё ещё на этом шаге.
  Future<void> _loadRoute(GeoPoint src, GeoPoint dst) async {
    final pts = await Api.route(src, dst);
    if (!mounted || !identical(_dst, dst) || _step != _Step.choose) return;
    setState(() => _route = pts);
    _fitRoute(pts);
  }

  Future<void> _confirmDst() {
    _editDstOld = null;
    return _setDestination(_centerPoint());
  }

  /// Нажали на значок B: карта встаёт на него, двигаем и подтверждаем заново.
  void _editDst() {
    final dst = _dst;
    if (dst == null || _busy || _step != _Step.choose) return;
    setState(() {
      _editDstOld = dst;
      _draggedSinceLocate = true;
      _step = _Step.pickDst;
      _route = const <LatLng>[];
      _addr = dst.text;
      _error = null;
    });
    _flyer.flyTo(LatLng(dst.lat, dst.lon), 16);
    _touch();
  }

  /// Нажали на значок A: меняем место подачи, точка B сохраняется.
  void _editSrc() {
    final src = _src;
    if (src == null || _busy || _step != _Step.choose) return;
    setState(() {
      _editSrcOld = src;
      _draggedSinceLocate = true;
      _editDstKeep = _dst;
      _step = _Step.pickSrc;
      _src = null;
      _route = const <LatLng>[];
      _addr = src.text;
      _error = null;
    });
    _flyer.flyTo(LatLng(src.lat, src.lon), 16);
    _touch();
  }

  /// Новое место подачи выбрано; B прежняя (или поездка без B).
  Future<void> _confirmSrcEdit() async {
    final keep = _editDstKeep;
    final src = _centerPoint();
    _editSrcOld = null;
    _editDstKeep = null;
    if (keep == null) return _goNow();
    setState(() => _src = src);
    await _setDestination(keep);
  }

  bool get _editingSrc => _editSrcOld != null && _step == _Step.pickSrc;

  /// «Ketdik»: вызвать такси только с точкой подачи. Куда ехать, клиент скажет
  /// водителю; цена — подача по тарифу, итог по таксометру.
  Future<void> _goNow() async {
    hideKeyboard();
    final src = _centerPoint();
    setState(() {
      _src = src;
      _dst = null;
      _busy = true;
      _error = null;
    });
    try {
      final quotes = await Api.quote(src, null);
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _tariffId = quotes.isEmpty ? null : quotes.first.tariffId;
        _step = _Step.choose;
        _busy = false;
      });
      _touch();
      _flyer.flyTo(LatLng(src.lat, src.lon), 16);
    } catch (e) {
      _fail(e);
    }
  }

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
    final dst = _dst; // null — «Ketdik», без пункта B
    if (tariff == null || src == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      int id;
      try {
        id = await Api.createOrder(src, dst, tariff.tariffId, _comment);
      } catch (e) {
        // Сервер ответил ошибкой или слишком долго молчал, но заказ мог уже
        // уйти диспетчеру — проверяем, прежде чем показывать ошибку.
        final int? found = await Api.activeOrder().catchError((Object _) => null);
        if (found == null) rethrow;
        id = found;
      }
      await AppState.instance.setOrderInfo(
        src.text.isEmpty ? t('pickup_default') : src.text,
        dst == null
            ? t('dest_tell_driver')
            : (dst.text.isEmpty ? t('dest_default') : dst.text),
        tariff.name,
        src.lat,
        src.lon,
      );
      if (dst != null) await AppState.instance.addRecent(dst.text, dst.lat, dst.lon);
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

  /// Вернулись в приложение (в том числе из настроек, где дали разрешение) —
  /// снова включаем поток GPS.
  Future<void> _resumeGps() async {
    try {
      final p = await Geolocator.checkPermission();
      if (p == LocationPermission.always || p == LocationPermission.whileInUse) {
        _watchPosition();
      }
    } catch (_) {}
  }

  /// В фоне таймер может не сработать: проверяем при возвращении в приложение.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    // GPS в фоне не держим — бережём батарею
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _posSub?.cancel();
      _posSub = null;
    }
    if (state == AppLifecycleState.resumed) {
      _loadCars();
      _resumeGps();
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
      _editSrcOld = null;
      _editDstKeep = null;
      _editDstOld = null;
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
    // Отмена правки точки: возвращаем прежние A и B.
    final oldSrc = _editSrcOld;
    if (oldSrc != null && _step == _Step.pickSrc) {
      final keep = _editDstKeep;
      _editSrcOld = null;
      _editDstKeep = null;
      setState(() => _src = oldSrc);
      if (keep != null) {
        _setDestination(keep);
      } else {
        _flyer.flyTo(LatLng(oldSrc.lat, oldSrc.lon), 16).then((_) {
          if (mounted) _goNow();
        });
      }
      return;
    }
    final oldDst = _editDstOld;
    if (oldDst != null && _step == _Step.pickDst) {
      _editDstOld = null;
      _setDestination(oldDst);
      return;
    }
    setState(() {
      _error = null;
      if (_step == _Step.choose && _dst == null) {
        _step = _Step.pickSrc; // поездка без B: назад сразу к точке подачи
        _src = null;
      } else if (_step == _Step.choose) {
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
    final result = await showTextSheet(
      context,
      title: t('comment'),
      hint: t('comment_hint'),
      initial: _comment,
      maxLength: 300,
      maxLines: 4,
      icon: Icons.chat_bubble_outline_rounded,
    );
    if (result != null && mounted) setState(() => _comment = result);
  }

  List<Marker> _markers() {
    final markers = <Marker>[];
    final src = _src;
    final dst = _dst;
    // пока выбираем «куда», пин стоит в центре экрана — второй не рисуем
    if (dst != null && _step == _Step.choose) {
      markers.add(destinationMarker(LatLng(dst.lat, dst.lon), onTap: _editDst));
    }
    if (src != null && _step != _Step.pickSrc) {
      markers.add(logoMarker(LatLng(src.lat, src.lon),
          onTap: _step == _Step.choose ? _editSrc : null));
    }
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
      canPop: _step == _Step.pickSrc && !typing && !_editingSrc,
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
                    _draggedSinceLocate = true;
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
                      // hasGesture бывает и у инерции после свайпа — поэтому
                      // «клиент взялся за карту» ставим только по касанию пальцем
                      // (Listener ниже), иначе кнопка «моё место» во время
                      // скольжения карты сама себя отменяла.
                      if (hasGesture) _scheduleAddress();
                    },
                  ),
                  children: [
                    const BaseMap(),
                    if (_step == _Step.pickSrc) LiveCarsLayer(cars: _cars),
                    if (_step == _Step.choose && _dst != null && _route.length >= 2)
                      AnimatedRouteLayer(points: _route),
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
                      child: _topBar(),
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

  /// Верхняя строка: логотип, бонусы, профиль. Размеры считаются от ширины
  /// экрана (эталон — 400 dp), поэтому на маленьком и большом телефоне
  /// пропорции одинаковые. Если места всё равно мало — плашки плавно ужимаются,
  /// кнопка профиля всегда остаётся на экране.
  Widget _topBar() {
    return LayoutBuilder(builder: (context, box) {
      final k = (box.maxWidth / 368).clamp(0.85, 1.3);
      final h = 48 * k;
      BoxDecoration chip() => BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(h / 2),
            boxShadow: softShadow,
          );
      Widget fit(Widget child, Alignment align) => Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, alignment: align, child: child),
          );
      final left = _step == _Step.pickSrc && !_editingSrc
          ? fit(
              Container(
                height: h,
                padding: EdgeInsets.only(left: 4 * k, right: 16 * k),
                decoration: chip(),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  LogoBadge(size: h - 8 * k),
                  SizedBox(width: 8 * k),
                  BrandWordmark(size: 16 * k),
                ]),
              ),
              Alignment.centerLeft)
          : MapButton(
              icon: Icons.arrow_back,
              tooltip: t('back'),
              onPressed: _busy ? null : _back,
            );
      final bonus = (_bonus > 0 && _step == _Step.pickSrc)
          ? fit(
              Container(
                height: h,
                padding: EdgeInsets.symmetric(horizontal: 14 * k),
                decoration: chip(),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.card_giftcard, size: 20 * k, color: Brand.green),
                  SizedBox(width: 6 * k),
                  // плашка всегда белая — текст всегда тёмный
                  Text('${money(_bonus)} ${t('bonus')}',
                      style: man(15 * k,
                          weight: FontWeight.w800, color: const Color(0xFF101413))),
                ]),
              ),
              Alignment.centerRight)
          : null;
      return Row(children: [
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [left, if (bonus != null) ...[SizedBox(width: 8 * k), bonus]],
          ),
        ),
        SizedBox(width: 8 * k),
        MapButton(icon: Icons.person_outline, tooltip: t('menu'), onPressed: _openMenu),
      ]);
    });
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
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: Brand.dark ? const BorderSide(color: Color(0x66FFFFFF), width: 1.2) : BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Brand.accent, width: 2),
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
        if (_editingSrc)
          PrimaryButton(
              text: t('from_here'), onPressed: _busy ? null : _confirmSrcEdit, busy: _busy)
        else ...[
        SizedBox(
          height: 60,
          child: FilledButton(
            onPressed: _openSearch,
            style: FilledButton.styleFrom(
              backgroundColor: Brand.light,
              foregroundColor: Brand.ink,
              alignment: Alignment.centerLeft,
              side: Brand.dark ? const BorderSide(color: Color(0x66FFFFFF), width: 1.2) : BorderSide.none,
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
        const SizedBox(height: 10),
        // Без пункта B: такси к точке на карте, куда ехать — скажете водителю.
        PrimaryButton(text: t('go_now'), onPressed: _busy ? null : _goNow, busy: _busy),
        ],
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
      car = Image.asset('assets/labo.png', height: 42);
    } else {
      car = Icon(Icons.local_taxi, size: 40, color: Brand.accent);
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
              color: selected ? Brand.accent : Brand.line,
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
              Text(sum == null ? '—' : (q.min ? t('price_from').replaceAll('{p}', money(sum)) : money(sum)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: unb(14, color: Brand.accent)),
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
            side: BorderSide(color: Brand.edge),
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
    final open = _dst == null;
    return [
      Text(t('choose_tariff'), style: unb(17)),
      if (open) ...[
        const SizedBox(height: 6),
        Row(children: [
          Icon(Icons.info_outline, size: 16, color: Brand.grey),
          const SizedBox(width: 6),
          Expanded(
            child: Text(t('open_trip_note'),
                style: man(13, weight: FontWeight.w600, color: Brand.grey)),
          ),
        ]),
      ],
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
        trailing: sum == null
            ? null
            : (open
                ? t('price_from').replaceAll('{p}', money(sum))
                : "${money(sum)} ${t('sum')}"),
        onPressed: selected == null ? null : _order,
        busy: _busy,
      ),
    ];
  }
}
