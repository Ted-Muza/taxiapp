import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_state.dart';
import 'home_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> callDispatcher() async {
  await launchUrl(Uri(scheme: 'tel', path: dispatcherPhone));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _server;
  final TextEditingController _code = TextEditingController();
  bool _busy = false;

  /// Второй шаг: null — ещё вводим имя и номер, 'sms' или 'password' — ждём код.
  String? _method;
  String _sentPhone = '';
  String _sentName = '';
  String _sentServer = '';
  String? _error;

  /// Поле адреса сервера показываем, если адрес не вписан при сборке,
  /// или после пяти нажатий на знак (служебный вход для проверки).
  int _logoTaps = 0;
  bool get _askServer => defaultServerUrl.isEmpty || _logoTaps >= 5;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: AppState.instance.name);
    final saved = AppState.instance.phone;
    _phone = TextEditingController(
        text: saved.startsWith('998') ? saved.substring(3) : saved);
    final savedUrl = AppState.instance.serverUrl;
    _server = TextEditingController(
        text: savedUrl.isNotEmpty ? savedUrl : defaultServerUrl);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _server.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    final typed = _server.text.trim();
    final server = (_askServer && typed.isNotEmpty) ? typed : defaultServerUrl;
    if (name.length < 2) {
      setState(() => _error = t('need_name'));
      return;
    }
    if (digits.length < 9 || server.isEmpty) {
      setState(() => _error = t('fill_all'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final phone =
          digits.length >= 12 && digits.startsWith('998') ? digits : '998$digits';
      final method = await Api.loginStart(server, phone, name);
      if (!mounted) return;
      setState(() {
        _method = method;
        _sentPhone = phone;
        _sentName = name;
        _sentServer = server;
        _code.clear();
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : t('err_network');
        _busy = false;
      });
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length < 4) {
      setState(() => _error = t(_method == 'password' ? 'need_password' : 'need_code'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.loginVerify(_sentServer, _sentPhone, _sentName, code);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const HomePage()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : t('err_network');
        _busy = false;
      });
    }
  }

  void _back() => setState(() {
        _method = null;
        _error = null;
      });

  Future<void> _switchLang() async {
    final next = AppState.instance.lang == 'uz' ? 'ru' : 'uz';
    await AppState.instance.setLang(next);
    if (mounted) setState(() {});
  }

  InputDecoration _decoration(String label, {String? prefix, String? hint}) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: prefix,
      prefixStyle: man(18, weight: FontWeight.w700, color: Brand.grey),
      filled: true,
      fillColor: Brand.card,
      enabledBorder: border(Brand.line, 1),
      focusedBorder: border(Brand.accent, 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: Brand.rind,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => setState(() => _logoTaps++),
                          child: const LogoBadge(size: 44),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const BrandWordmark(size: 16),
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: _switchLang,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            minimumSize: const Size(48, 44),
                          ),
                          child: Text(AppState.instance.lang == 'uz' ? "O'zbekcha" : 'Русский'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),
                    Text(
                        t(_method == null
                            ? 'enter_name_phone'
                            : _method == 'password'
                                ? 'enter_password'
                                : 'enter_code'),
                        style: unb(24,
                            weight: FontWeight.w800, color: Colors.white, height: 1.25)),
                    const SizedBox(height: 10),
                    Text(_method == null ? t('login_note') : '+$_sentPhone',
                        style: man(15, color: Brand.headerSub, height: 1.45)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                children: [
                  if (_method == null) ...[
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 60,
                      style: man(18, weight: FontWeight.w700),
                      decoration: _decoration(t('your_name'), hint: t('name_hint'))
                          .copyWith(counterText: ''),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      style: man(18, weight: FontWeight.w700),
                      decoration: _decoration(t('phone'), prefix: '+998 ', hint: '90 123 45 67'),
                    ),
                    if (_askServer) ...[
                      const SizedBox(height: 16),
                      TextField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        style: man(16, weight: FontWeight.w600),
                        decoration: _decoration(t('server'), hint: 'http://192.168.1.10:8080'),
                      ),
                    ],
                  ] else ...[
                    TextField(
                      controller: _code,
                      autofocus: true,
                      obscureText: _method == 'password',
                      keyboardType: _method == 'password'
                          ? TextInputType.visiblePassword
                          : TextInputType.number,
                      autofillHints:
                          _method == 'password' ? null : const [AutofillHints.oneTimeCode],
                      maxLength: _method == 'password' ? 100 : 6,
                      style: man(22, weight: FontWeight.w700),
                      decoration:
                          _decoration(t(_method == 'password' ? 'password' : 'sms_code'))
                              .copyWith(counterText: ''),
                      onSubmitted: (_) => _verify(),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error, style: man(14, weight: FontWeight.w600, color: Brand.danger)),
                  ],
                  const SizedBox(height: 20),
                  PrimaryButton(
                      text: t(_method == null ? 'continue' : 'login'),
                      onPressed: _method == null ? _login : _verify,
                      busy: _busy),
                  if (_method != null)
                    TextButton(
                      onPressed: _busy ? null : _back,
                      child: Text(t('change_number'),
                          style: man(15, weight: FontWeight.w700, color: Brand.accent)),
                    ),
                  const SizedBox(height: 32),
                  SizedBox(
                    height: 56,
                    child: FilledButton.icon(
                      onPressed: callDispatcher,
                      style: FilledButton.styleFrom(
                        backgroundColor: Brand.successBg,
                        foregroundColor: Brand.accent,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: const Icon(Icons.phone_outlined),
                      label: Text(t('call_order'),
                          style: man(15, weight: FontWeight.w700, color: Brand.accent)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
