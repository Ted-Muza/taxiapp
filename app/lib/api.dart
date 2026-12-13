import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'app_state.dart';
import 'strings.dart';
import 'widgets.dart' show CarPos;

class ApiException implements Exception {
  ApiException(this.message, this.status);
  final String message;
  final int status;

  @override
  String toString() => message;
}

class GeoPoint {
  GeoPoint(this.lat, this.lon, [this.text = '']);
  final double lat;
  final double lon;
  final String text;

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon, 'text': text};
}

class TariffQuote {
  TariffQuote(this.tariffId, this.name, this.sum, this.car, {this.min = false});
  final int tariffId;
  final String name;
  final num? sum;
  final String car; // spark | cobalt | labo | box | ""
  /// true — поездка без пункта B: [sum] это цена подачи, итог по таксометру
  final bool min;
}

class AddressItem {
  AddressItem(this.title, this.sub, this.lat, this.lon);
  final String title;
  final String sub;
  final double lat;
  final double lon;
}

class Me {
  Me(this.name, this.bonus);
  final String name;
  final num bonus;
}

class InfoItem {
  InfoItem(this.title, this.text, this.date);
  final String title;
  final String text;
  final String date;
}

/// Контакты поддержки, акции и новости. Правятся на сервере в content.json.
class Info {
  Info(this.support, this.promos, this.news);
  final Map<String, String> support;
  final List<InfoItem> promos;
  final List<InfoItem> news;
}

class HistoryItem {
  HistoryItem(this.orderId, this.time, this.from, this.to, this.sum, this.finished);
  final int orderId;
  final DateTime? time;
  final String from;
  final String to;
  final num sum;
  final bool finished;
}

class OrderStatus {
  OrderStatus({
    required this.stateKind,
    required this.car,
    required this.carNumber,
    required this.sum,
    this.crewLat,
    this.crewLon,
    this.etaMin,
    this.driverName = '',
    this.driverPhone = '',
    this.from = '',
    this.to = '',
    this.tariff = '',
    this.tariffCar = '',
    this.created,
    this.sourceTime,
    this.finishTime,
    this.fromPoint,
    this.toPoint,
  });
  final String stateKind;
  final String car;
  final String carNumber;
  final num? sum;
  final double? crewLat;
  final double? crewLon;
  final int? etaMin;
  final String driverName;
  final String driverPhone;
  final String from;
  final String to;
  final String tariff;
  final String tariffCar; // картинка машины тарифа: spark, cobalt, labo, box
  final DateTime? created;
  final DateTime? sourceTime;
  final DateTime? finishTime;
  final LatLng? fromPoint;
  final LatLng? toPoint;

  bool get closed => stateKind == 'finished' || stateKind == 'aborted';
}

/// Запросы к посреднику. Приложение ничего не знает о Такси-Мастере.
class Api {
  static String normalizeUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return url;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// Одно соединение на всё приложение: не тратим время на новое
  /// HTTPS-рукопожатие при каждом запросе (машины опрашиваются часто).
  static final http.Client _http = http.Client();

  static Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? baseUrl,
    bool auth = true,
  }) async {
    final state = AppState.instance;
    final uri = Uri.parse('${baseUrl ?? state.serverUrl}$path');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth) headers['Authorization'] = 'Bearer ${state.token}';

    http.Response resp;
    try {
      if (method == 'GET') {
        resp = await _http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      } else if (method == 'DELETE') {
        resp = await _http.delete(uri, headers: headers).timeout(const Duration(seconds: 20));
      } else {
        resp = await _http
            .post(uri, headers: headers, body: jsonEncode(body ?? <String, dynamic>{}))
            .timeout(const Duration(seconds: 20));
      }
    } catch (_) {
      throw ApiException(t('err_network'), 0);
    }

    Map<String, dynamic> data = <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {
      // тело не JSON — оставляем пустым
    }
    if (resp.statusCode >= 400) {
      final detail = data['detail'];
      throw ApiException(detail is String ? detail : 'HTTP ${resp.statusCode}', resp.statusCode);
    }
    return data;
  }

  /// Шаг 1: сервер отвечает, чем подтверждать номер — 'sms' или 'password'.
  static Future<String> loginStart(String serverUrl, String phone, String name) async {
    final data = await _send('POST', '/api/login/start',
        body: {'phone': phone, 'name': name},
        baseUrl: normalizeUrl(serverUrl),
        auth: false);
    return (data['method'] as String?) ?? 'sms';
  }

  /// Шаг 2: код из СМС или пароль тестового пользователя.
  static Future<void> loginVerify(
      String serverUrl, String phone, String name, String code) async {
    final url = normalizeUrl(serverUrl);
    final data = await _send('POST', '/api/login/verify',
        body: {'phone': phone, 'name': name, 'code': code}, baseUrl: url, auth: false);
    await AppState.instance.saveLogin(url, data['token'] as String,
        data['phone'] as String, (data['name'] as String?) ?? name);
  }

  /// [dst] == null — «Ketdik»: адрес клиент скажет водителю.
  /// Маршрут по дорогам от A до B (OSRM). Если сервис недоступен —
  /// прямая линия, чтобы на карте всё равно было видно направление.
  static Future<List<LatLng>> route(GeoPoint a, GeoPoint b) async {
    final from = LatLng(a.lat, a.lon);
    final to = LatLng(b.lat, b.lon);
    final straight = <LatLng>[from, to];
    try {
      final uri = Uri.parse('https://router.project-osrm.org/route/v1/driving/'
          '${a.lon},${a.lat};${b.lon},${b.lat}?overview=full&geometries=geojson');
      final r = await _http.get(uri).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return straight;
      final routes = (jsonDecode(r.body) as Map<String, dynamic>)['routes'] as List;
      if (routes.isEmpty) return straight;
      final coords = (routes.first as Map)['geometry']['coordinates'] as List;
      final pts = <LatLng>[
        for (final c in coords)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      return pts.length < 2 ? straight : <LatLng>[from, ...pts, to];
    } catch (_) {
      return straight;
    }
  }

  static Future<List<TariffQuote>> quote(GeoPoint src, GeoPoint? dst) async {
    final data = await _send('POST', '/api/quote',
        body: {'src': src.toJson(), if (dst != null) 'dst': dst.toJson()});
    final list = (data['tariffs'] as List<dynamic>? ?? <dynamic>[]);
    return list.map((dynamic e) {
      final m = e as Map<String, dynamic>;
      return TariffQuote(m['tariff_id'] as int, m['name'] as String, m['sum'] as num?,
          (m['car'] as String?) ?? '',
          min: m['min'] == true);
    }).toList();
  }

  static Future<int> createOrder(
      GeoPoint src, GeoPoint? dst, int tariffId, String comment) async {
    final data = await _send('POST', '/api/orders', body: {
      'src': src.toJson(),
      if (dst != null) 'dst': dst.toJson(),
      'tariff_id': tariffId,
      'comment': comment,
    });
    return data['order_id'] as int;
  }

  static Future<OrderStatus> orderStatus(int orderId) async {
    final data = await _send('GET', '/api/orders/$orderId');
    final crew = data['crew'];
    return OrderStatus(
      stateKind: (data['state_kind'] as String?) ?? 'unknown',
      car: (data['car'] as String?) ?? '',
      carNumber: (data['car_number'] as String?) ?? '',
      sum: data['sum'] as num?,
      crewLat: crew is Map<String, dynamic> ? (crew['lat'] as num?)?.toDouble() : null,
      crewLon: crew is Map<String, dynamic> ? (crew['lon'] as num?)?.toDouble() : null,
      etaMin: (data['eta_min'] as num?)?.toInt(),
      driverName: (data['driver_name'] as String?) ?? '',
      driverPhone: (data['driver_phone'] as String?) ?? '',
      from: (data['from'] as String?) ?? '',
      to: (data['to'] as String?) ?? '',
      tariff: (data['tariff'] as String?) ?? '',
      tariffCar: (data['tariff_car'] as String?) ?? '',
      created: DateTime.tryParse((data['created'] as String?) ?? ''),
      sourceTime: DateTime.tryParse((data['source_time'] as String?) ?? ''),
      finishTime: DateTime.tryParse((data['finish_time'] as String?) ?? ''),
      fromPoint: _point(data['from_point']),
      toPoint: _point(data['to_point']),
    );
  }

  static LatLng? _point(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final lat = (raw['lat'] as num?)?.toDouble();
    final lon = (raw['lon'] as num?)?.toDouble();
    return (lat == null || lon == null) ? null : LatLng(lat, lon);
  }

  static Future<int?> activeOrder() async {
    final data = await _send('GET', '/api/orders/active');
    return (data['order_id'] as num?)?.toInt();
  }

  static Future<void> review(int orderId, int rating, String text) async {
    await _send('POST', '/api/orders/$orderId/review',
        body: {'rating': rating, 'text': text});
  }

  static Future<List<AddressItem>> addresses(String query) async {
    final data =
        await _send('GET', '/api/addresses?q=${Uri.encodeQueryComponent(query)}');
    final list = (data['items'] as List<dynamic>? ?? <dynamic>[]);
    return list.map((dynamic e) {
      final m = e as Map<String, dynamic>;
      return AddressItem(m['title'] as String, (m['sub'] as String?) ?? '',
          (m['lat'] as num).toDouble(), (m['lon'] as num).toDouble());
    }).toList();
  }

  static Future<String> reverse(double lat, double lon) async {
    final data = await _send('GET', '/api/reverse?lat=$lat&lon=$lon');
    return (data['title'] as String?) ?? '';
  }

  /// Свободные машины рядом. [CarPos.id] не меняется между запросами,
  /// поэтому машину можно плавно вести от старой точки к новой.
  static Future<List<CarPos>> cars(double lat, double lon) async {
    final data = await _send('GET', '/api/cars?lat=$lat&lon=$lon');
    final list = (data['cars'] as List<dynamic>? ?? <dynamic>[]);
    final out = <CarPos>[];
    for (var i = 0; i < list.length; i++) {
      final m = list[i] as Map<String, dynamic>;
      final dir = (m['direction'] as num?)?.toDouble();
      out.add(CarPos(
        (m['id'] as String?) ?? '#$i',
        LatLng((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble()),
        (dir == null || dir == 0) ? null : dir,
      ));
    }
    return out;
  }

  static Future<Me> me() async {
    final data = await _send('GET', '/api/me');
    return Me((data['name'] as String?) ?? '', (data['bonus'] as num?) ?? 0);
  }

  static Future<String> setName(String name) async {
    final data = await _send('POST', '/api/me/name', body: {'name': name});
    return (data['name'] as String?) ?? name;
  }

  static Future<List<HistoryItem>> history() async {
    final data = await _send('GET', '/api/history');
    final list = (data['items'] as List<dynamic>? ?? <dynamic>[]);
    return list.map((dynamic e) {
      final m = e as Map<String, dynamic>;
      return HistoryItem(
        (m['order_id'] as num).toInt(),
        DateTime.tryParse((m['time'] as String?) ?? ''),
        (m['from'] as String?) ?? '',
        (m['to'] as String?) ?? '',
        (m['sum'] as num?) ?? 0,
        (m['finished'] as bool?) ?? false,
      );
    }).toList();
  }

  static Future<void> cancelOrder(int orderId) async {
    await _send('POST', '/api/orders/$orderId/cancel');
  }

  static List<SavedAddress> _savedFrom(Map<String, dynamic> data) {
    final list = (data['items'] as List<dynamic>? ?? <dynamic>[]);
    final result = list.map((dynamic e) {
      final m = e as Map<String, dynamic>;
      return SavedAddress(
        (m['id'] as num).toInt(),
        (m['kind'] as String?) ?? 'fav',
        (m['title'] as String?) ?? '',
        (m['lat'] as num).toDouble(),
        (m['lon'] as num).toDouble(),
        (m['name'] as String?) ?? '',
      );
    }).toList();
    const order = <String, int>{'home': 0, 'work': 1, 'fav': 2};
    result.sort((a, b) => (order[a.kind] ?? 3).compareTo(order[b.kind] ?? 3));
    return result;
  }

  static Future<List<SavedAddress>> savedAddresses() async =>
      _savedFrom(await _send('GET', '/api/me/addresses'));

  static Future<List<SavedAddress>> saveAddress(
      String kind, String title, double lat, double lon, {String name = ''}) async {
    final data = await _send('POST', '/api/me/addresses',
        body: {'kind': kind, 'title': title, 'name': name, 'lat': lat, 'lon': lon});
    return _savedFrom(data);
  }

  static Future<List<SavedAddress>> deleteAddress(int id) async =>
      _savedFrom(await _send('DELETE', '/api/me/addresses/$id'));

  static List<InfoItem> _items(dynamic raw) {
    final list = (raw as List<dynamic>? ?? <dynamic>[]);
    return list.map((dynamic e) {
      final m = e as Map<String, dynamic>;
      return InfoItem(
        (m['title'] as String?) ?? '',
        (m['text'] as String?) ?? '',
        (m['date'] as String?) ?? (m['until'] as String?) ?? '',
      );
    }).where((i) => i.title.isNotEmpty).toList();
  }

  static Future<Info> info() async {
    final data = await _send('GET', '/api/info');
    final support = <String, String>{};
    final raw = data['support'];
    if (raw is Map<String, dynamic>) {
      raw.forEach((key, dynamic value) => support[key] = '$value');
    }
    return Info(support, _items(data['promos']), _items(data['news']));
  }

  /// Удаляет данные клиента на сервере (требование Google Play).
  static Future<void> deleteAccount() async {
    await _send('DELETE', '/api/me');
  }
}
