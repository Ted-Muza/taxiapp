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

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    serverUrl = _prefs.getString('serverUrl') ?? defaultServerUrl;
    token = _prefs.getString('token') ?? '';
    phone = _prefs.getString('phone') ?? '';
    lang = _prefs.getString('lang') ?? 'uz';
    activeOrderId = _prefs.getInt('activeOrderId');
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
}
