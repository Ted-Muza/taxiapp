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

Future<PmTilesVectorTileProvider> _loadMap() {
  return _mapProvider ??= PmTilesVectorTileProvider.fromSource(
          '${AppState.instance.serverUrl}/maps/uzbekistan.pmtiles')
      .catchError((Object e) {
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
