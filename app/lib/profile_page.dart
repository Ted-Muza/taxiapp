import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_state.dart';
import 'history_page.dart';
import 'login_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

const String appVersion = '0.7.0';

String prettyPhone(String p) {
  if (p.length == 12 && p.startsWith('998')) {
    return '+998 ${p.substring(3, 5)} ${p.substring(5, 8)} ${p.substring(8, 10)} ${p.substring(10)}';
  }
  return '+$p';
}

Future<void> _call(String number) async {
  await launchUrl(Uri(scheme: 'tel', path: number));
}

/// Белая карточка со строками меню.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(const Divider(height: 1, indent: 60, color: Brand.line));
      rows.add(children[i]);
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.icon,
      required this.title,
      this.sub,
      this.trailing,
      this.onTap,
      this.color = Brand.rind});
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final subtitle = sub;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: man(16,
                          weight: FontWeight.w700,
                          color: color == Brand.danger ? Brand.danger : Brand.ink)),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, style: man(13, color: Brand.grey)),
                  ],
                ],
              ),
            ),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : const Icon(Icons.chevron_right, color: Brand.grey)),
          ],
        ),
      ),
    );
  }
}

AppBar _bar(String title) => AppBar(
      backgroundColor: Brand.milk,
      surfaceTintColor: Brand.milk,
      title: Text(title, style: unb(17)),
    );

// ---------- профиль ----------

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  num _bonus = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await Api.me();
      if (!mounted) return;
      if (me.name.isNotEmpty) await AppState.instance.setName(me.name);
      if (mounted) setState(() => _bonus = me.bonus);
    } catch (_) {
      // профиль покажем из того, что помнит телефон
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

  Widget _quick(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: Icon(icon, color: Brand.rind, size: 26),
              ),
              const SizedBox(height: 8),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: man(13, weight: FontWeight.w700, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  void _safety() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(t('safety'), style: unb(18)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(t('safety_note'), style: man(14, color: Brand.grey, height: 1.45)),
              ),
              _Row(
                  icon: Icons.headset_mic_outlined,
                  title: '${t('operator')}: $dispatcherPhone',
                  onTap: () => _call(dispatcherPhone)),
              _Row(
                  icon: Icons.local_police_outlined,
                  title: '${t('police')}: 102',
                  color: Brand.danger,
                  onTap: () => _call('102')),
              _Row(
                  icon: Icons.medical_services_outlined,
                  title: '${t('ambulance')}: 103',
                  color: Brand.danger,
                  onTap: () => _call('103')),
            ],
          ),
        ),
      ),
    );
  }

  void _info() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LogoBadge(size: 64),
              const SizedBox(height: 14),
              Text(t('brand'), style: unb(20)),
              const SizedBox(height: 6),
              Text('${t('version')} $appVersion', style: man(14, color: Brand.grey)),
              const SizedBox(height: 14),
              Text(t('about'),
                  textAlign: TextAlign.center, style: man(15, height: 1.5)),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final name = state.name.isEmpty ? t('guest') : state.name;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Brand.rind,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          tooltip: t('back'),
                        ),
                        const Spacer(),
                        if (_bonus > 0)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                                color: Brand.flesh,
                                borderRadius: BorderRadius.circular(20)),
                            child: Text('${money(_bonus)} ${t('bonus')}',
                                style: man(13,
                                    weight: FontWeight.w800, color: Colors.white)),
                          ),
                      ],
                    ),
                    Container(
                      width: 92,
                      height: 92,
                      alignment: Alignment.center,
                      decoration:
                          const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: Text(name.characters.first.toUpperCase(),
                          style: unb(38, weight: FontWeight.w800, color: Brand.rind)),
                    ),
                    const SizedBox(height: 14),
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: unb(22, weight: FontWeight.w800, color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(prettyPhone(state.phone),
                        style: man(15, color: Brand.headerSub)),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _quick(Icons.schedule, t('orders'), () => _open(const HistoryPage())),
                        _quick(Icons.headset_mic_outlined, t('support'),
                            () => _call(dispatcherPhone)),
                        _quick(Icons.place_outlined, t('addresses'),
                            () => _open(const AddressesPage())),
                        _quick(Icons.settings_outlined, t('settings'),
                            () => _open(const SettingsPage())),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Group(children: [
            _Row(
              icon: Icons.card_giftcard,
              title: t('bonuses'),
              sub: t('bonuses_sub'),
              trailing: Text(money(_bonus), style: unb(15, color: Brand.rind)),
            ),
            _Row(
              icon: Icons.payments_outlined,
              title: t('payment'),
              sub: t('cash'),
              trailing: const Icon(Icons.money, color: Brand.green),
            ),
          ]),
          _Group(children: [
            _Row(
                icon: Icons.local_taxi_outlined,
                title: t('work_taxi'),
                sub: t('work_taxi_sub'),
                onTap: () => _call(dispatcherPhone)),
            _Row(icon: Icons.shield_outlined, title: t('safety'), onTap: _safety),
          ]),
          _Group(children: [
            _Row(icon: Icons.info_outline, title: t('info'), onTap: _info),
          ]),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ---------- адреса ----------

class AddressesPage extends StatefulWidget {
  const AddressesPage({super.key});

  @override
  State<AddressesPage> createState() => _AddressesPageState();
}

class _AddressesPageState extends State<AddressesPage> {
  @override
  Widget build(BuildContext context) {
    final items = AppState.instance.recents;
    return Scaffold(
      appBar: _bar(t('addresses')),
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(t('no_addresses'),
                    textAlign: TextAlign.center, style: man(15, color: Brand.grey)),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(top: 8),
              children: [
                _Group(children: [
                  for (final r in List<Map<String, dynamic>>.of(items))
                    _Row(
                      icon: Icons.place_outlined,
                      title: (r['title'] as String?) ?? '',
                      trailing: IconButton(
                        tooltip: t('delete'),
                        icon: const Icon(Icons.close, color: Brand.grey),
                        onPressed: () async {
                          await AppState.instance
                              .removeRecent((r['title'] as String?) ?? '');
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                ]),
              ],
            ),
    );
  }
}

// ---------- настройки ----------

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Future<void> _editName() async {
    final controller = TextEditingController(text: AppState.instance.name);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(t('your_name'), style: unb(17)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(t('back'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.rind),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await Api.setName(value);
      await AppState.instance.setName(saved);
      if (mounted) setState(() {});
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : t('err_network'))));
    }
  }

  Future<void> _lang(String value) async {
    await AppState.instance.setLang(value);
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(t('logout_q'), style: unb(17)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('no'))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('yes'))),
        ],
      ),
    );
    if (yes != true) return;
    await AppState.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginPage()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    Widget mark(String code) => state.lang == code
        ? const Icon(Icons.check_circle, color: Brand.green)
        : const Icon(Icons.circle_outlined, color: Brand.line);
    return Scaffold(
      appBar: _bar(t('settings')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8),
        children: [
          _Group(children: [
            _Row(
                icon: Icons.person_outline,
                title: t('your_name'),
                sub: state.name,
                onTap: _editName),
            _Row(
                icon: Icons.phone_outlined,
                title: t('phone'),
                sub: prettyPhone(state.phone)),
          ]),
          _Group(children: [
            _Row(
                icon: Icons.language,
                title: "O'zbekcha",
                trailing: mark('uz'),
                onTap: () => _lang('uz')),
            _Row(
                icon: Icons.language,
                title: 'Русский',
                trailing: mark('ru'),
                onTap: () => _lang('ru')),
          ]),
          _Group(children: [
            _Row(
                icon: Icons.logout,
                title: t('logout'),
                color: Brand.danger,
                trailing: const SizedBox.shrink(),
                onTap: _logout),
          ]),
        ],
      ),
    );
  }
}
