import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'profile_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ссылку на Telegram можно писать как @name, name или полным адресом.
Uri? telegramUri(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;
  if (value.startsWith('@')) value = value.substring(1);
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    value = 'https://t.me/${value.replaceFirst('t.me/', '')}';
  }
  return Uri.tryParse(value);
}

Future<void> _open(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Widget _heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
      child: Text(text, style: unb(14, color: Brand.grey)),
    );

// ---------- поддержка ----------

class SupportPage extends StatefulWidget {
  const SupportPage({super.key});

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  Map<String, String> _support = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await Api.info();
      if (mounted) setState(() => _support = info.support);
    } catch (_) {
      // без связи покажем хотя бы звонок оператору
    }
  }

  @override
  Widget build(BuildContext context) {
    final telegram = telegramUri(_support['telegram'] ?? '');
    final phone = (_support['phone'] ?? '').isEmpty ? dispatcherPhone : _support['phone']!;
    final instagram = (_support['instagram'] ?? '').trim();
    return Scaffold(
      appBar: menuBar(t('support')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Text(t('support_note'), style: man(15, color: Brand.grey, height: 1.45)),
          ),
          MenuGroup(children: [
            if (telegram != null)
              MenuRow(
                icon: Icons.send_outlined,
                title: t('write_telegram'),
                onTap: () => _open(telegram),
              ),
            MenuRow(
              icon: Icons.headset_mic_outlined,
              title: '${t('call_operator')}: $phone',
              onTap: () => _open(Uri(scheme: 'tel', path: phone)),
            ),
            if (instagram.isNotEmpty)
              MenuRow(
                icon: Icons.camera_alt_outlined,
                title: 'Instagram',
                onTap: () => _open(Uri.parse(instagram.startsWith('http')
                    ? instagram
                    : 'https://instagram.com/${instagram.replaceFirst('@', '')}')),
              ),
          ]),
          MenuGroup(children: [
            MenuRow(
              icon: Icons.campaign_outlined,
              title: t('news'),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const NewsPage())),
            ),
          ]),
        ],
      ),
    );
  }
}

// ---------- акции и новости ----------

class NewsPage extends StatefulWidget {
  const NewsPage({super.key});

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  Info? _info;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final info = await Api.info();
      if (mounted) setState(() => _info = info);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _card(InfoItem item, {bool accent = false}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent ? Brand.flesh : Brand.line, width: accent ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.title, style: unb(15)),
          if (item.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(item.text, style: man(14, height: 1.45)),
          ],
          if (item.date.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(item.date, style: man(12, color: Brand.grey)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    Widget body;
    if (info == null) {
      body = Center(
        child: _failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t('load_error'), style: man(15, color: Brand.grey)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: Text(t('retry'))),
                ],
              )
            : const CircularProgressIndicator(color: Brand.green),
      );
    } else if (info.promos.isEmpty && info.news.isEmpty) {
      body = Center(child: Text(t('no_news'), style: man(15, color: Brand.grey)));
    } else {
      body = ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          if (info.promos.isNotEmpty) ...[
            _heading(t('promos')),
            for (final p in info.promos) _card(p, accent: true),
          ],
          if (info.news.isNotEmpty) ...[
            _heading(t('news_only')),
            for (final n in info.news) _card(n),
          ],
        ],
      );
    }
    return Scaffold(appBar: menuBar(t('news')), body: body);
  }
}

// ---------- способ оплаты и карты ----------

class CardsPage extends StatelessWidget {
  const CardsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: menuBar(t('payment')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          MenuGroup(children: [
            MenuRow(
              icon: Icons.money,
              title: t('cash'),
              trailing: const Icon(Icons.check_circle, color: Brand.green),
            ),
            MenuRow(
              icon: Icons.credit_card,
              title: t('card_pay'),
              sub: t('soon'),
            ),
          ]),
          _heading(t('cards')),
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Brand.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Brand.line),
            ),
            child: Column(
              children: [
                Icon(Icons.credit_card_off_outlined, size: 40, color: Brand.grey),
                const SizedBox(height: 12),
                Text(t('no_cards'), style: unb(15)),
                const SizedBox(height: 8),
                Text(t('cards_soon'),
                    textAlign: TextAlign.center,
                    style: man(14, color: Brand.grey, height: 1.45)),
                const SizedBox(height: 16),
                // Номера карт не собираем, пока нет платёжной системы: нужен её безопасный ввод.
                OutlinedButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.add),
                  label: Text(t('add_card')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
