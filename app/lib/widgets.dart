import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import 'app_state.dart';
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

/// Файл карты лежит в Cloudflare R2 (maps.tarvuztaxi.uz), чтобы не грузить офисный интернет.
/// Если там недоступен — берём копию с нашего сервера.
const String mapFileUrl = String.fromEnvironment('MAP_URL',
    defaultValue: 'https://maps.tarvuztaxi.uz/uzbekistan.pmtiles');

Future<PmTilesVectorTileProvider> _openMap() async {
  try {
    return await PmTilesVectorTileProvider.fromSource(mapFileUrl);
  } catch (_) {
    return PmTilesVectorTileProvider.fromSource(
        '${AppState.instance.serverUrl}/maps/uzbekistan.pmtiles');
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
          return VectorTileLayer(
            key: ValueKey<bool>(Brand.dark),
            theme: Brand.dark ? _darkTheme : _lightTheme,
            tileProviders: TileProviders(<String, VectorTileProvider>{'protomaps': provider}),
          );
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
Marker logoMarker(LatLng point) {
  return Marker(
    point: point,
    width: LogoPin.width,
    height: LogoPin.height * 2 - 10,
    alignment: Alignment.center,
    child: const Align(alignment: Alignment.topCenter, child: LogoPin()),
  );
}

/// Точка назначения — тёмно-зелёный квадрат.
Marker destinationMarker(LatLng point) {
  return Marker(
    point: point,
    width: 22,
    height: 22,
    child: Container(
      decoration: BoxDecoration(
        color: Brand.rind,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: softShadow,
      ),
    ),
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
  const MapButton({super.key, required this.icon, required this.tooltip, this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
          color: Brand.card, shape: BoxShape.circle, boxShadow: softShadow),
      child: IconButton(
        icon: Icon(icon, color: Brand.ink),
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

/// Машина на карте, вид сверху, носом по направлению [heading] (градусы).
class CarIcon extends StatelessWidget {
  const CarIcon({super.key, this.heading = 0, this.size = 44, this.color});
  final double heading;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: heading * math.pi / 180,
      child: CustomPaint(
        size: Size(size * 0.5, size),
        painter: _CarPainter(color ?? const Color(0xFFFFFFFF)),
      ),
    );
  }
}

class _CarPainter extends CustomPainter {
  _CarPainter(this.body);
  final Color body;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = Radius.circular(w * 0.38);
    final car = RRect.fromRectAndCorners(Rect.fromLTWH(0, 0, w, h),
        topLeft: r, topRight: r, bottomLeft: Radius.circular(w * 0.28),
        bottomRight: Radius.circular(w * 0.28));
    // тень
    canvas.drawRRect(car.shift(Offset(0, h * 0.04)),
        Paint()..color = const Color(0x55000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    // кузов
    canvas.drawRRect(car, Paint()..color = body);
    canvas.drawRRect(car, Paint()
      ..color = const Color(0x33000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
    final glass = Paint()..color = const Color(0xFF2B3A44);
    // лобовое стекло
    final front = ui.Path()
      ..moveTo(w * 0.14, h * 0.30)
      ..quadraticBezierTo(w * 0.5, h * 0.22, w * 0.86, h * 0.30)
      ..lineTo(w * 0.78, h * 0.42)
      ..quadraticBezierTo(w * 0.5, h * 0.38, w * 0.22, h * 0.42)
      ..close();
    canvas.drawPath(front, glass);
    // крыша
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.2, h * 0.44, w * 0.6, h * 0.26),
            Radius.circular(w * 0.12)),
        Paint()..color = Color.lerp(body, const Color(0xFF000000), 0.06)!);
    // заднее стекло
    final rear = ui.Path()
      ..moveTo(w * 0.22, h * 0.73)
      ..quadraticBezierTo(w * 0.5, h * 0.71, w * 0.78, h * 0.73)
      ..lineTo(w * 0.84, h * 0.84)
      ..quadraticBezierTo(w * 0.5, h * 0.88, w * 0.16, h * 0.84)
      ..close();
    canvas.drawPath(rear, glass);
    // фары и шашка такси
    final light = Paint()..color = const Color(0xFFFFE9A8);
    canvas.drawOval(Rect.fromLTWH(w * 0.1, h * 0.02, w * 0.22, h * 0.06), light);
    canvas.drawOval(Rect.fromLTWH(w * 0.68, h * 0.02, w * 0.22, h * 0.06), light);
    final stop = Paint()..color = const Color(0xFFE8194B);
    canvas.drawRect(Rect.fromLTWH(w * 0.1, h * 0.95, w * 0.2, h * 0.03), stop);
    canvas.drawRect(Rect.fromLTWH(w * 0.7, h * 0.95, w * 0.2, h * 0.03), stop);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.34, h * 0.53, w * 0.32, h * 0.08),
            Radius.circular(w * 0.04)),
        Paint()..color = const Color(0xFF1FA94C));
  }

  @override
  bool shouldRepaint(_CarPainter old) => old.body != body;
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
