import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_state.dart';
import 'history_page.dart';
import 'login_page.dart';
import 'map_pick_page.dart';
import 'more_pages.dart';
import 'search_page.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

const String appVersion = '1.0.17';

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
class MenuGroup extends StatelessWidget {
  const MenuGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, indent: 60, color: Brand.line));
      rows.add(children[i]);
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }
}

class MenuRow extends StatelessWidget {
  const MenuRow(
      {required this.icon,
      required this.title,
      this.sub,
      this.trailing,
      this.onTap,
      this.color});
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final subtitle = sub;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color ?? Brand.accent, size: 26),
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
                    : Icon(Icons.chevron_right, color: Brand.grey)),
          ],
        ),
      ),
    );
  }
}

AppBar menuBar(String title) => AppBar(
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
      backgroundColor: Brand.card,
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
              MenuRow(
                  icon: Icons.headset_mic_outlined,
                  title: '${t('operator')}: $dispatcherPhone',
                  onTap: () => _call(dispatcherPhone)),
              MenuRow(
                  icon: Icons.local_police_outlined,
                  title: '${t('police')}: 102',
                  color: Brand.danger,
                  onTap: () => _call('102')),
              MenuRow(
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
      backgroundColor: Brand.card,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LogoBadge(size: 64),
              const SizedBox(height: 14),
              BrandWordmark(size: 20, onDark: Brand.dark),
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
                          style: unb(38, weight: FontWeight.w800, color: Brand.accent)),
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
                            () => _open(const SupportPage())),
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
          MenuGroup(children: [
            MenuRow(
              icon: Icons.card_giftcard,
              title: t('bonuses'),
              sub: t('bonuses_sub'),
              trailing: Text(money(_bonus), style: unb(15, color: Brand.accent)),
            ),
            MenuRow(
              icon: Icons.payments_outlined,
              title: t('payment'),
              sub: t('cash'),
              onTap: () => _open(const CardsPage()),
            ),
            MenuRow(
              icon: Icons.campaign_outlined,
              title: t('news'),
              onTap: () => _open(const NewsPage()),
            ),
          ]),
          MenuGroup(children: [
            MenuRow(
                icon: Icons.local_taxi_outlined,
                title: t('work_taxi'),
                sub: t('work_taxi_sub'),
                onTap: () => _call(dispatcherPhone)),
            MenuRow(icon: Icons.shield_outlined, title: t('safety'), onTap: _safety),
          ]),
          MenuGroup(children: [
            MenuRow(icon: Icons.info_outline, title: t('info'), onTap: _info),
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
  List<SavedAddress> _saved = AppState.instance.saved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await Api.savedAddresses();
      AppState.instance.saved = list;
      if (mounted) setState(() => _saved = list);
    } catch (_) {
      // покажем то, что уже знаем
    }
  }

  SavedAddress? _of(String kind) {
    for (final a in _saved) {
      if (a.kind == kind) return a;
    }
    return null;
  }

  void _toast(Object e) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : t('err_network'))));
  }

  /// Добавление адреса: сначала где (поиск или карта), потом своё название.
  Future<void> _pick(String kind) async {
    final how = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.map_outlined, color: Brand.green),
              title: Text(t('pick_on_map'), style: man(15, weight: FontWeight.w700)),
              onTap: () => Navigator.of(ctx).pop('map'),
            ),
            ListTile(
              leading: const Icon(Icons.search, color: Brand.green),
              title: Text(t('search_addr'), style: man(15, weight: FontWeight.w700)),
              onTap: () => Navigator.of(ctx).pop('search'),
            ),
          ],
        ),
      ),
    );
    if (how == null || !mounted) return;
    final heading = t(kind == 'home' ? 'home' : (kind == 'work' ? 'work' : 'favorites'));
    AddressItem? item;
    if (how == 'map') {
      item = await Navigator.of(context).push<AddressItem>(
        MaterialPageRoute<AddressItem>(builder: (_) => MapPickPage(title: heading)),
      );
    } else {
      final result = await Navigator.of(context).push<SearchResult>(
        MaterialPageRoute<SearchResult>(
          builder: (_) => SearchPage(
            pickupTitle: '',
            title: heading,
            showPickup: false,
            allowMap: false,
            useSaved: false,
          ),
        ),
      );
      item = result?.address;
    }
    if (item == null || !mounted) return;
    final name = await _askName(item.title, required: kind == 'fav');
    if (name == null || !mounted) return;
    try {
      final list = await Api.saveAddress(kind, item.title, item.lat, item.lon, name: name);
      AppState.instance.saved = list;
      if (mounted) setState(() => _saved = list);
    } catch (e) {
      if (mounted) _toast(e);
    }
  }

  /// Спрашивает название. null — клиент передумал.
  Future<String?> _askName(String address, {required bool required}) {
    final controller = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(t('addr_name'), style: unb(16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(address, style: man(13, color: Brand.grey)),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                maxLength: 60,
                decoration: InputDecoration(
                  hintText: t('addr_name_hint'),
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(t('back')),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (required && text.isEmpty) {
                  setLocal(() => error = t('addr_name_need'));
                  return;
                }
                Navigator.of(ctx).pop(text);
              },
              child: Text(t('save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _remove(int id) async {
    try {
      final list = await Api.deleteAddress(id);
      AppState.instance.saved = list;
      if (mounted) setState(() => _saved = list);
    } catch (e) {
      if (mounted) _toast(e);
    }
  }

  Widget _slot(String kind, IconData icon, String addKey) {
    final a = _of(kind);
    return MenuRow(
      icon: icon,
      title: t(kind),
      sub: a == null ? t(addKey) : (a.name.isEmpty ? a.title : '${a.name} · ${a.title}'),
      onTap: () => _pick(kind),
      trailing: a == null
          ? null
          : IconButton(
              tooltip: t('delete'),
              icon: Icon(Icons.close, color: Brand.grey),
              onPressed: () => _remove(a.id),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final favs = _saved.where((a) => a.kind == 'fav').toList();
    final recents = AppState.instance.recents;
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
          child: Text(text, style: unb(14, color: Brand.grey)),
        );
    return Scaffold(
      appBar: menuBar(t('addresses')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          MenuGroup(children: [
            _slot('home', Icons.home_outlined, 'add_home'),
            _slot('work', Icons.work_outline, 'add_work'),
          ]),
          heading(t('favorites')),
          MenuGroup(children: [
            for (final a in favs)
              MenuRow(
                icon: Icons.favorite_border,
                title: a.name.isEmpty ? a.title : a.name,
                sub: a.name.isEmpty ? null : a.title,
                trailing: IconButton(
                  tooltip: t('delete'),
                  icon: Icon(Icons.close, color: Brand.grey),
                  onPressed: () => _remove(a.id),
                ),
              ),
            MenuRow(
              icon: Icons.add_circle_outline,
              title: t('add_fav'),
              onTap: () => _pick('fav'),
            ),
          ]),
          if (recents.isNotEmpty) ...[
            heading(t('recent_addr')),
            MenuGroup(children: [
              for (final r in List<Map<String, dynamic>>.of(recents))
                MenuRow(
                  icon: Icons.history,
                  title: (r['title'] as String?) ?? '',
                  trailing: IconButton(
                    tooltip: t('delete'),
                    icon: Icon(Icons.close, color: Brand.grey),
                    onPressed: () async {
                      await AppState.instance.removeRecent((r['title'] as String?) ?? '');
                      if (mounted) setState(() {});
                    },
                  ),
                ),
            ]),
          ],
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
        backgroundColor: Brand.card,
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
        backgroundColor: Brand.card,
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

  Future<void> _deleteAccount() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Brand.card,
        title: Text(t('delete_account_q'), style: unb(17)),
        content: Text(t('delete_account_note'), style: man(14, height: 1.45)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('no'))),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(t('delete_account'), style: man(14, color: Brand.danger))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await Api.deleteAccount();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.message : t('err_network'))));
      return;
    }
    await AppState.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginPage()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    Widget themeMark(String mode) => state.themeMode == mode
        ? const Icon(Icons.check_circle, color: Brand.green)
        : Icon(Icons.circle_outlined, color: Brand.line);
    Widget mark(String code) => state.lang == code
        ? const Icon(Icons.check_circle, color: Brand.green)
        : Icon(Icons.circle_outlined, color: Brand.line);
    return Scaffold(
      appBar: menuBar(t('settings')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8),
        children: [
          MenuGroup(children: [
            MenuRow(
                icon: Icons.person_outline,
                title: t('your_name'),
                sub: state.name,
                onTap: _editName),
            MenuRow(
                icon: Icons.phone_outlined,
                title: t('phone'),
                sub: prettyPhone(state.phone)),
          ]),
          MenuGroup(children: [
            for (final m in const <String>['system', 'light', 'dark'])
              MenuRow(
                  icon: m == 'dark'
                      ? Icons.dark_mode_outlined
                      : (m == 'light' ? Icons.light_mode_outlined : Icons.brightness_auto),
                  title: t('theme_$m'),
                  sub: m == 'system' ? t('theme_note') : null,
                  trailing: themeMark(m),
                  onTap: () => AppState.instance.setThemeMode(m)),
          ]),
          MenuGroup(children: [
            MenuRow(
                icon: Icons.language,
                title: "O'zbekcha",
                trailing: mark('uz'),
                onTap: () => _lang('uz')),
            MenuRow(
                icon: Icons.language,
                title: 'Русский',
                trailing: mark('ru'),
                onTap: () => _lang('ru')),
          ]),
          MenuGroup(children: [
            MenuRow(
                icon: Icons.logout,
                title: t('logout'),
                color: Brand.danger,
                trailing: const SizedBox.shrink(),
                onTap: _logout),
            MenuRow(
                icon: Icons.delete_forever_outlined,
                title: t('delete_account'),
                color: Brand.danger,
                trailing: const SizedBox.shrink(),
                onTap: _deleteAccount),
          ]),
        ],
      ),
    );
  }
}
