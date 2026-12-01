import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// Адрес посредника по умолчанию. Задаётся при сборке:
/// flutter build apk --dart-define=API_URL=http://1.2.3.4:8080
const String defaultServerUrl = String.fromEnvironment('API_URL', defaultValue: '');

/// Адрес, сохранённый клиентом на сервере: дом, работа или избранное.
class SavedAddress {
  SavedAddress(this.id, this.kind, this.title, this.lat, this.lon, [this.name = '']);
  final int id;

  /// Своё название, которое дал клиент («Onamning uyi»). Может быть пустым.
  final String name;
  final String kind; // home | work | fav
  final String title;
  final double lat;
  final double lon;
}

/// Растёт при смене темы: по нему приложение перерисовывается целиком.
final ValueNotifier<int> themeEpoch = ValueNotifier<int>(0);

/// То, что приложение помнит между запусками.
class AppState {
  AppState._();
  static final AppState instance = AppState._();

  late SharedPreferences _prefs;

  String serverUrl = '';
  String token = '';
  String phone = '';
  String name = '';
  String lang = 'uz';

  /// Тема: system | light | dark.
  String themeMode = 'light';

  /// Любимые адреса с сервера (обновляются при открытии экранов).
  List<SavedAddress> saved = <SavedAddress>[];
  int? activeOrderId;

  /// Данные активного заказа для экрана статуса.
  String orderFrom = '';
  String orderTo = '';
  String orderTariff = '';
  double? orderLat;
  double? orderLon;

  /// Недавние адреса назначения: {title, lat, lon}, новые сверху.
  List<Map<String, dynamic>> recents = <Map<String, dynamic>>[];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    serverUrl = _prefs.getString('serverUrl') ?? defaultServerUrl;
    token = _prefs.getString('token') ?? '';
    phone = _prefs.getString('phone') ?? '';
    lang = _prefs.getString('lang') ?? 'uz';
    themeMode = _prefs.getString('themeMode') ?? 'light';
    applyTheme();
    activeOrderId = _prefs.getInt('activeOrderId');
    orderFrom = _prefs.getString('orderFrom') ?? '';
    name = _prefs.getString('name') ?? '';
    orderTo = _prefs.getString('orderTo') ?? '';
    orderTariff = _prefs.getString('orderTariff') ?? '';
    orderLat = _prefs.getDouble('orderLat');
    orderLon = _prefs.getDouble('orderLon');
    try {
      final raw = jsonDecode(_prefs.getString('recents') ?? '[]') as List<dynamic>;
      recents = raw.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      recents = <Map<String, dynamic>>[];
    }
  }

  bool get loggedIn => token.isNotEmpty && serverUrl.isNotEmpty;

  Future<void> saveLogin(
      String url, String newToken, String newPhone, String newName) async {
    serverUrl = url;
    token = newToken;
    phone = newPhone;
    name = newName;
    await _prefs.setString('name', newName);
    await _prefs.setString('serverUrl', url);
    await _prefs.setString('token', newToken);
    await _prefs.setString('phone', newPhone);
  }

  Future<void> logout() async {
    token = '';
    activeOrderId = null;
    await _prefs.remove('token');
    await _prefs.remove('activeOrderId');
  }

  Future<void> setName(String value) async {
    name = value;
    await _prefs.setString('name', value);
  }

  Future<void> removeRecent(String title) async {
    recents.removeWhere((r) => r['title'] == title);
    await _prefs.setString('recents', jsonEncode(recents));
  }

  /// Выставляет цвета под выбранную тему (для режима «как в системе» смотрит на телефон).
  void applyTheme() {
    final system = WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
    Brand.dark = themeMode == 'dark' || (themeMode == 'system' && system);
  }

  Future<void> setThemeMode(String value) async {
    themeMode = value;
    await _prefs.setString('themeMode', value);
    applyTheme();
    themeEpoch.value++;
  }

  Future<void> setLang(String value) async {
    lang = value;
    await _prefs.setString('lang', value);
  }

  Future<void> setActiveOrder(int? id) async {
    activeOrderId = id;
    if (id == null) {
      await _prefs.remove('activeOrderId');
    } else {
      await _prefs.setInt('activeOrderId', id);
    }
  }

  Future<void> setOrderInfo(
      String from, String to, String tariff, double lat, double lon) async {
    orderFrom = from;
    orderTo = to;
    orderTariff = tariff;
    orderLat = lat;
    orderLon = lon;
    await _prefs.setString('orderFrom', from);
    await _prefs.setString('orderTo', to);
    await _prefs.setString('orderTariff', tariff);
    await _prefs.setDouble('orderLat', lat);
    await _prefs.setDouble('orderLon', lon);
  }

  Future<void> addRecent(String title, double lat, double lon) async {
    if (title.isEmpty) return;
    recents.removeWhere((r) => r['title'] == title);
    recents.insert(0, <String, dynamic>{'title': title, 'lat': lat, 'lon': lon});
    if (recents.length > 5) recents = recents.sublist(0, 5);
    await _prefs.setString('recents', jsonEncode(recents));
  }
}
