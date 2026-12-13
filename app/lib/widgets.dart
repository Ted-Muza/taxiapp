import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import 'app_state.dart';
import 'strings.dart';
import 'theme.dart';

const LatLng defaultCenter = LatLng(40.8118, 69.2055); // Бука
const String tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String tileUserAgent = 'uz.tarvuz.taxi';
const String dispatcherPhone = '1057';

/// Запасная карта: обычные плитки OpenStreetMap. Нужна, только пока нашего файла карты нет.
TileLayer mapTiles() =>
    TileLayer(urlTemplate: tileUrl, userAgentPackageName: tileUserAgent);

/// Наша карта Узбекистана читается кусками с нашего же сервера (бэкенд, папка maps).
Future<PmTilesVectorTileProvider>? _mapProvider;

/// Адрес файла карты в Cloudflare R2 задаётся при сборке (--dart-define=MAP_URL=...).
/// Пока R2 не включён, адрес пустой и карта сразу берётся с нашего сервера,
/// без лишней попытки на несуществующий адрес (из-за неё карта появлялась позже).
const String mapFileUrl = String.fromEnvironment('MAP_URL');

Future<PmTilesVectorTileProvider> _openMap() async {
  final server = '${AppState.instance.serverUrl}/maps/uzbekistan.pmtiles';
  if (mapFileUrl.isEmpty) return PmTilesVectorTileProvider.fromSource(server);
  try {
    return await PmTilesVectorTileProvider.fromSource(mapFileUrl)
        .timeout(const Duration(seconds: 6));
  } catch (_) {
    return PmTilesVectorTileProvider.fromSource(server);
  }
}

Future<PmTilesVectorTileProvider> _loadMap() {
  return _mapProvider ??= _openMap().catchError((Object e) {
    _mapProvider = null; // в следующий раз попробуем снова
    throw e;
  });
}

/// У обоих стилей внутреннее имя `default`, и библиотека путала их в кеше
/// (тёмная тема не включалась). Даём каждому своё имя.
final _lightTheme = ProtomapsThemes.lightV4().copyWith(id: 'tarvuz-light');
final _darkTheme = ProtomapsThemes.darkV4().copyWith(id: 'tarvuz-dark');

const ColorFilter _nightBlue = ColorFilter.matrix(<double>[
  0.60, 0, 0, 0, 10, //
  0, 0.78, 0, 0, 22, //
  0, 0, 1.00, 0, 52, //
  0, 0, 0, 1, 0,
]);

/// Основа карты для FlutterMap: светлая или тёмная, как выбрана тема приложения.
class BaseMap extends StatelessWidget {
  const BaseMap({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PmTilesVectorTileProvider>(
      future: _loadMap(),
      builder: (context, snap) {
        final provider = snap.data;
        if (provider != null) {
          final layer = VectorTileLayer(
            key: ValueKey<bool>(Brand.dark),
            theme: Brand.dark ? _darkTheme : _lightTheme,
            tileProviders: TileProviders(<String, VectorTileProvider>{'protomaps': provider}),
          );
          if (!Brand.dark) return layer;
          // Ночная карта синяя, как в Яндексе: перекрашиваем чёрно-серую тёмную тему
          // в тёмно-синие тона (фон — глубокий синий, дороги и подписи — голубоватые).
          return ColorFiltered(colorFilter: _nightBlue, child: layer);
        }
        if (snap.hasError) return mapTiles();
        return const SizedBox.shrink();
      },
    );
  }
}

final List<BoxShadow> softShadow = <BoxShadow>[
  BoxShadow(
    color: Brand.ink.withAlpha(36),
    blurRadius: 14,
    offset: const Offset(0, 4),
  ),
];

/// Карту не крутим двумя пальцами: север всегда сверху, пины стоят прямо,
/// машины смотрят туда, куда едут.
/// Границы приближения. Файл карты подробный до ~15-го уровня, дальше библиотека
/// растягивает его плитки; на 19+ плиток уже не было и карта становилась серой
/// клеткой. До 18 карта видна всегда.
const double mapMinZoom = 5;
const double mapMaxZoom = 18;

/// Убирает клавиатуру (например, касанием карты).
void hideKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

const InteractionOptions noRotate =
    InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate);

/// Ввод короткого текста в нижней шторке: заголовок, крупное поле и одна
/// большая кнопка «Saqlash». null — клиент передумал.
Future<String?> showTextSheet(
  BuildContext context, {
  required String title,
  String hint = '',
  String initial = '',
  int maxLength = 200,
  int maxLines = 1,
  IconData? icon,
  TextCapitalization capitalization = TextCapitalization.sentences,
}) {
  final controller = TextEditingController(text: initial);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Brand.successBg, shape: BoxShape.circle),
                  child: Icon(icon, size: 20, color: Brand.dark ? Colors.white : Brand.rind),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text(title, style: unb(17))),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: controller,
            autofocus: true,
            maxLength: maxLength,
            minLines: maxLines > 1 ? 3 : 1,
            maxLines: maxLines,
            textCapitalization: capitalization,
            style: man(16, weight: FontWeight.w600),
            decoration: InputDecoration(hintText: hint),
            onSubmitted: maxLines == 1 ? (v) => Navigator.of(ctx).pop(v.trim()) : null,
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            text: t('save'),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          ),
        ],
      ),
    ),
  ).whenComplete(controller.dispose);
}

/// Синяя точка «я здесь».
Marker myLocationMarker(LatLng p) => Marker(
      point: p,
      width: 22,
      height: 22,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF2F80ED),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: softShadow,
          ),
        ),
      ),
    );

/// Знак Tarvuz в белом круге — так требует брендбук на пёстром фоне.
class LogoBadge extends StatelessWidget {
  const LogoBadge({super.key, this.size = 40, this.shadow = false});
  final double size;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: shadow ? softShadow : null,
      ),
      child: Image.asset('assets/logo.png', width: size * 0.62),
    );
  }
}

/// Метка на карте: знак в круге и точка, показывающая место.
/// Высота 64, точка — в самом низу по центру.
class LogoPin extends StatelessWidget {
  const LogoPin({super.key});
  static const double width = 46;
  static const double height = 64;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Column(
        children: [
          const LogoBadge(size: 46, shadow: true),
          const SizedBox(height: 8),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: Brand.rind,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Маркер-знак для MarkerLayer: точка метки стоит ровно на координате.
Marker logoMarker(LatLng point, {VoidCallback? onTap}) {
  return Marker(
    point: point,
    width: LogoPin.width,
    height: LogoPin.height * 2 - 10,
    alignment: Alignment.center,
    rotate: true,
    child: Align(
        alignment: Alignment.topCenter,
        child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onTap, child: const LogoPin())),
  );
}

/// Точка назначения «Manzil»: точка пина стоит ровно на координате.
Marker destinationMarker(LatLng point, {VoidCallback? onTap}) {
  return Marker(
    point: point,
    width: DestinationPin.width,
    height: DestinationPin.height * 2 - 10,
    alignment: Alignment.center,
    rotate: true,
    child: Align(
        alignment: Alignment.topCenter,
        child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onTap, child: const DestinationPin())),
  );
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
      {super.key, required this.text, this.trailing, this.onPressed, this.busy = false});
  final String text;
  final String? trailing;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final trailingText = trailing;
    return SizedBox(
      height: 56,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Brand.rind,
          disabledBackgroundColor: Brand.rind.withAlpha(140),
          side: Brand.dark ? const BorderSide(color: Color(0x66FFFFFF), width: 1.2) : BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
        child: busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
              )
            : Row(
                mainAxisAlignment: trailingText == null
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(text,
                        overflow: TextOverflow.ellipsis,
                        style: unb(14, color: Colors.white)),
                  ),
                  if (trailingText != null)
                    Text(trailingText, style: unb(14, color: Colors.white)),
                ],
              ),
      ),
    );
  }
}

/// Нижняя белая панель со скруглением и «ручкой».
class BottomSheetPanel extends StatelessWidget {
  const BottomSheetPanel({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Brand.ink.withAlpha(30),
            blurRadius: 30,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD0D5DD),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.destination});
  final bool destination;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: destination ? Brand.flesh : Colors.white,
        shape: BoxShape.circle,
        border: destination ? null : Border.all(color: Brand.green, width: 3),
      ),
    );
  }
}

/// Две строки маршрута: откуда и куда.
class RouteRows extends StatelessWidget {
  const RouteRows({super.key, required this.from, required this.to});
  final String from;
  final String to;

  Widget _row(String text, bool destination) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          _Dot(destination: destination),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: man(15, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Brand.light,
        borderRadius: BorderRadius.circular(16),
        border: Brand.outline,
      ),
      child: Column(
        children: [
          _row(from, false),
          Divider(height: 1, color: Brand.line, indent: 24),
          _row(to, true),
        ],
      ),
    );
  }
}

/// Круглая белая кнопка поверх карты.
class MapButton extends StatelessWidget {
  const MapButton(
      {super.key, required this.icon, required this.tooltip, this.onPressed, this.busy = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy; // крутится, пока ищем — видно, что нажатие сработало

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
          color: Brand.card,
          shape: BoxShape.circle,
          border: Brand.outline,
          boxShadow: softShadow),
      child: IconButton(
        icon: busy
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Brand.ink))
            : Icon(icon, color: Brand.ink),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}


/// Надпись «Tarvuz Taxi» как в брендбуке: Tarvuz зелёным, Taxi красным.
/// [onDark] — для тёмного фона: зелёный берём светлее, чтобы читался.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.size = 16, this.onDark = false});
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final green = onDark ? Brand.green : Brand.rind;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: 'Tarvuz ', style: unb(size, weight: FontWeight.w800, color: green)),
        TextSpan(text: 'Taxi', style: unb(size, weight: FontWeight.w800, color: Brand.flesh)),
      ]),
      maxLines: 1,
    );
  }
}

/// Плавный «перелёт» карты к точке, как в Яндексе: центр и масштаб меняются
/// вместе; если лететь далеко, карта на полпути немного отдаляется.
/// Создаётся в State с TickerProviderStateMixin, [dispose] — в его dispose.
class MapFlyer {
  MapFlyer(this.map, this.vsync);
  final MapController map;
  final TickerProvider vsync;
  AnimationController? _ctrl;

  /// true — долетели; false — перебили (клиент взялся за карту или новый перелёт).
  Future<bool> flyTo(LatLng dest, double zoom) async {
    // Старый перелёт убираем и ОБЯЗАТЕЛЬНО забываем. Раньше ссылка оставалась:
    // если следующая точка совпадала с текущей (выход ниже по «meters < 1»),
    // новый контроллер не создавался, и следующий вызов второй раз вызывал
    // dispose() у уже закрытого — исключение. Оно глушилось в _locate(),
    // поэтому кнопка «моё место» работала один раз и потом молча умирала.
    final old = _ctrl;
    _ctrl = null;
    old?.dispose();
    final cam = map.camera;
    final start = cam.center;
    final z0 = cam.zoom;
    final meters = metersBetween(start, dest);
    if (meters < 1 && (z0 - zoom).abs() < 0.01) return true;
    // 0,5 с рядом, до 1,2 с на другой конец города
    final ms = (500 + meters / 20).clamp(500, 1200).round();
    // далеко — на середине пути отдаляемся, чтобы было видно, куда летим
    final dip = meters > 1500 ? (math.log(meters / 1500) / math.ln2).clamp(0.0, 3.0) : 0.0;
    final ctrl = AnimationController(vsync: vsync, duration: Duration(milliseconds: ms));
    _ctrl = ctrl;
    final curve = CurvedAnimation(parent: ctrl, curve: Curves.easeInOutCubic);
    curve.addListener(() {
      final v = curve.value;
      final lat = start.latitude + (dest.latitude - start.latitude) * v;
      final lon = start.longitude + (dest.longitude - start.longitude) * v;
      final z = z0 + (zoom - z0) * v - dip * math.sin(math.pi * v);
      map.move(LatLng(lat, lon), z);
    });
    try {
      await ctrl.forward().orCancel;
      return true;
    } on TickerCanceled {
      return false; // перебили новым перелётом или экран закрыли
    } finally {
      // долетели или перебили — контроллер больше не нужен
      if (identical(_ctrl, ctrl)) {
        _ctrl = null;
        ctrl.dispose();
      }
    }
  }

  /// Клиент сам тронул карту — сразу отдаём её ему.
  void stop() {
    final c = _ctrl;
    if (c != null && c.isAnimating) c.stop();
  }

  void dispose() {
    final c = _ctrl;
    _ctrl = null;
    c?.dispose();
  }
}

/// Направление движения в градусах (0 — на север, по часовой) от точки [a] к [b].
double bearingDeg(LatLng a, LatLng b) {
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final dLon = (b.longitude - a.longitude) * math.pi / 180;
  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Расстояние в метрах (для коротких отрезков достаточно точно).
double metersBetween(LatLng a, LatLng b) =>
    const Distance().as(LengthUnit.Meter, a, b);

/// Машина на карте: жёлтое такси сверху (assets/car.png), носом по [heading] (градусы).
/// [size] — длина машины в точках экрана.
class CarIcon extends StatelessWidget {
  const CarIcon({super.key, this.heading = 0, this.size = 48});
  final double heading;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: heading * math.pi / 180,
      child: Image.asset(
        'assets/car.png',
        width: size / 2,
        height: size,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      ),
    );
  }
}

/// Машина, которую надо показать: [id] не меняется между опросами сервера.
class CarPos {
  const CarPos(this.id, this.point, [this.direction]);
  final String id;
  final LatLng point;
  final double? direction; // куда смотрит по данным Такси-Мастера, если знает
}

class _Track {
  _Track(this.from, this.to, this.headFrom, this.headTo, this.start, this.duration);
  LatLng from;
  LatLng to;
  double headFrom;
  double headTo;
  Duration start;
  Duration duration;
  Duration lastChange = Duration.zero;

  static const Duration turn = Duration(milliseconds: 700);

  double _t(Duration now, Duration d) {
    if (d <= Duration.zero) return 1;
    final v = (now - start).inMicroseconds / d.inMicroseconds;
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }

  LatLng pos(Duration now) {
    final v = _t(now, duration);
    return LatLng(from.latitude + (to.latitude - from.latitude) * v,
        from.longitude + (to.longitude - from.longitude) * v);
  }

  double heading(Duration now) {
    final v = Curves.easeOut.transform(_t(now, turn));
    final diff = ((headTo - headFrom + 540) % 360) - 180; // кратчайший поворот
    return (headFrom + diff * v + 360) % 360;
  }

  bool done(Duration now) => now - start >= (duration > turn ? duration : turn);
}

/// Слой машин, которые плавно едут между обновлениями с сервера, как в Яндексе.
/// Перерисовывается только сам слой и только пока какая-то машина в движении.
class LiveCarsLayer extends StatefulWidget {
  const LiveCarsLayer({super.key, required this.cars, this.size = 48});
  final List<CarPos> cars;
  final double size;

  @override
  State<LiveCarsLayer> createState() => _LiveCarsLayerState();
}

class _LiveCarsLayerState extends State<LiveCarsLayer> with SingleTickerProviderStateMixin {
  final Stopwatch _clock = Stopwatch()..start();
  final Map<String, _Track> _tracks = <String, _Track>{};
  late final Ticker _ticker = createTicker((_) => _onTick());

  Duration get _now => _clock.elapsed;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(LiveCarsLayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.cars, widget.cars)) _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _sync() {
    final now = _now;
    final seen = <String>{};
    for (final c in widget.cars) {
      seen.add(c.id);
      final tr = _tracks[c.id];
      if (tr == null) {
        final h = c.direction ?? ((c.point.latitude * 1e5 + c.point.longitude * 1e5).abs() % 360);
        _tracks[c.id] = _Track(c.point, c.point, h, h, now, Duration.zero)..lastChange = now;
        continue;
      }
      final cur = tr.pos(now);
      final curHead = tr.heading(now);
      final dist = metersBetween(tr.to, c.point);
      if (dist < 2) continue; // стоит: не дёргаем
      if (dist > 1500) {
        // скачок (пропала связь): ставим сразу
        _tracks[c.id] = _Track(c.point, c.point, curHead, curHead, now, Duration.zero)
          ..lastChange = now;
        continue;
      }
      // Едем столько же времени, сколько прошло с прошлого сдвига машины:
      // так скорость на экране похожа на настоящую и машина не замирает.
      var d = now - tr.lastChange;
      if (d < const Duration(milliseconds: 1500)) d = const Duration(milliseconds: 1500);
      if (d > const Duration(seconds: 12)) d = const Duration(seconds: 12);
      final head = dist > 6 ? bearingDeg(cur, c.point) : (c.direction ?? curHead);
      _tracks[c.id] = _Track(cur, c.point, curHead, head, now, d)..lastChange = now;
    }
    _tracks.removeWhere((id, _) => !seen.contains(id));
    if (!_ticker.isActive && _tracks.values.any((t) => !t.done(now))) _ticker.start();
  }

  void _onTick() {
    final now = _now;
    if (_tracks.values.every((t) => t.done(now))) _ticker.stop();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final s = widget.size;
    return MarkerLayer(markers: <Marker>[
      for (final e in _tracks.entries)
        Marker(
          key: ValueKey<String>(e.key),
          point: e.value.pos(now),
          width: s,
          height: s,
          child: IgnorePointer(child: Center(child: CarIcon(heading: e.value.heading(now), size: s))),
        ),
    ]);
  }
}

/// Точка «Куда»: тёмная плашка с флажком и словом «Manzil», ножка и точка.
/// Точка внизу стоит ровно на координате.
class DestinationPin extends StatelessWidget {
  const DestinationPin({super.key});

  static const double height = 58;
  static const double width = 160;
  static const Color _red = Color(0xFFE8263D);

  @override
  Widget build(BuildContext context) {
    // На тёмной карте тёмная плашка терялась: там она белая с тёмной надписью.
    final Color bg = Brand.dark ? Colors.white : const Color(0xFF1E2228);
    final Color fg = Brand.dark ? const Color(0xFF1E2228) : Colors.white;
    return SizedBox(
      width: width,
      height: height,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.only(left: 6, right: 14),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(17),
              boxShadow: softShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(color: _red, shape: BoxShape.circle),
                  child: const Icon(Icons.flag_rounded, size: 15, color: Colors.white),
                ),
                const SizedBox(width: 8),
                Text(
                  t('dst_pin'),
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
          Container(width: 3, height: 14, color: bg),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: _red,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Зелёные круги, которые расходятся от точки подачи, пока ищем машину.
class PulseRings extends StatefulWidget {
  const PulseRings({super.key, this.size = 220});
  final double size;

  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final rings = <Widget>[];
        for (var i = 0; i < 3; i++) {
          final v = (_c.value + i / 3) % 1.0;
          final d = widget.size * (0.15 + 0.85 * v);
          rings.add(Container(
            width: d,
            height: d,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Brand.green.withAlpha((90 * (1 - v)).round()),
              border: Border.all(color: Brand.green.withAlpha((200 * (1 - v)).round()), width: 2),
            ),
          ));
        }
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(alignment: Alignment.center, children: rings),
        );
      },
    );
  }
}


/// Маршрут A→B, который плавно «прорисовывается» от точки подачи к точке
/// назначения. Новый список точек — анимация начинается заново.
class AnimatedRouteLayer extends StatefulWidget {
  const AnimatedRouteLayer({super.key, required this.points});
  final List<LatLng> points;

  @override
  State<AnimatedRouteLayer> createState() => _AnimatedRouteLayerState();
}

class _AnimatedRouteLayerState extends State<AnimatedRouteLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))
        ..forward();
  late List<double> _cum = _measure(widget.points);

  static List<double> _measure(List<LatLng> pts) {
    const d = Distance();
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + d(pts[i - 1], pts[i]));
    }
    return cum;
  }

  @override
  void didUpdateWidget(AnimatedRouteLayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.points, widget.points)) {
      _cum = _measure(widget.points);
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Начало маршрута длиной [t] от всей длины (0..1).
  List<LatLng> _prefix(double t) {
    final pts = widget.points;
    if (pts.length < 2 || t >= 1) return pts;
    final target = _cum.last * t;
    final out = <LatLng>[pts.first];
    for (var i = 1; i < pts.length; i++) {
      if (_cum[i] <= target) {
        out.add(pts[i]);
        continue;
      }
      final seg = _cum[i] - _cum[i - 1];
      final f = seg <= 0 ? 0.0 : (target - _cum[i - 1]) / seg;
      final a = pts[i - 1], b = pts[i];
      out.add(LatLng(a.latitude + (b.latitude - a.latitude) * f,
          a.longitude + (b.longitude - a.longitude) * f));
      break;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final pts = _prefix(Curves.easeInOutCubic.transform(_c.value));
        if (pts.length < 2) return const SizedBox.shrink();
        return PolylineLayer(polylines: <Polyline>[
          Polyline(
            points: pts,
            strokeWidth: 5,
            color: Brand.dark ? Colors.white : Brand.rind,
            borderStrokeWidth: 2,
            borderColor: Brand.dark ? const Color(0xCC0F1412) : Colors.white,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        ]);
      },
    );
  }
}
