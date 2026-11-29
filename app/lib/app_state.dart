import 'package:shared_preferences/shared_preferences.dart';

/// Адрес посредника по умолчанию. Задаётся при сборке:
/// flutter build apk --dart-define=API_URL=http://1.2.3.4:8080
const String defaultServerUrl = String.fromEnvironment('API_URL', defaultValue: '');

/// То, что приложение помнит между запусками.
class AppState {
  AppState._();
  static final AppState instance = AppState._();

  late SharedPreferences _prefs;

  String serverUrl = '';
  String token = '';
  String phone = '';
  String lang = 'uz';
  int? activeOrderId;

  /// Данные активного заказа для экрана статуса.
  String orderFrom = '';
  String orderTo = '';
  String orderTariff = '';
  double? orderLat;
  double? orderLon;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    serverUrl = _prefs.getString('serverUrl') ?? defaultServerUrl;
    token = _prefs.getString('token') ?? '';
    phone = _prefs.getString('phone') ?? '';
    lang = _prefs.getString('lang') ?? 'uz';
    activeOrderId = _prefs.getInt('activeOrderId');
    orderFrom = _prefs.getString('orderFrom') ?? '';
    orderTo = _prefs.getString('orderTo') ?? '';
    orderTariff = _prefs.getString('orderTariff') ?? '';
    orderLat = _prefs.getDouble('orderLat');
    orderLon = _prefs.getDouble('orderLon');
  }

  bool get loggedIn => token.isNotEmpty && serverUrl.isNotEmpty;

  Future<void> saveLogin(String url, String newToken, String newPhone) async {
    serverUrl = url;
    token = newToken;
    phone = newPhone;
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
}
