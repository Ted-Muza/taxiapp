import 'package:flutter/material.dart';

import 'api.dart';
import 'app_state.dart';
import 'home_page.dart';
import 'strings.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final TextEditingController _phone;
  late final TextEditingController _server;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _phone = TextEditingController(text: AppState.instance.phone);
    _server = TextEditingController(text: AppState.instance.serverUrl);
  }

  @override
  void dispose() {
    _phone.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_phone.text.trim().isEmpty || _server.text.trim().isEmpty) {
      setState(() => _error = t('fill_all'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.login(_server.text, _phone.text);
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

  Future<void> _switchLang() async {
    final next = AppState.instance.lang == 'uz' ? 'ru' : 'uz';
    await AppState.instance.setLang(next);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('title')),
        actions: [
          TextButton(
            onPressed: _switchLang,
            child: Text(AppState.instance.lang == 'uz' ? 'RU' : 'UZ'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            Icon(Icons.local_taxi,
                size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 32),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: t('phone'),
                hintText: '998 90 123 45 67',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _server,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: t('server'),
                hintText: 'http://1.2.3.4:8080',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(t('login')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
