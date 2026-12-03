import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_state.dart';
import 'strings.dart';
import 'theme.dart';

/// Результат экрана поиска: выбранный адрес или просьба выбрать точку на карте.
class SearchResult {
  SearchResult.address(AddressItem item)
      : address = item,
        pickOnMap = false;
  SearchResult.map()
      : address = null,
        pickOnMap = true;
  final AddressItem? address;
  final bool pickOnMap;
}

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.pickupTitle,
    this.title,
    this.showPickup = true,
    this.allowMap = true,
    this.useSaved = true,
  });
  final String pickupTitle;
  final String? title;
  final bool showPickup;
  final bool allowMap;

  /// Показывать дом, работу и любимые адреса сверху списка.
  final bool useSaved;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<AddressItem> _items = <AddressItem>[];
  bool _loading = false;
  bool _searched = false;
  int _requestNo = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (text.length < 2) {
      setState(() {
        _items = <AddressItem>[];
        _searched = false;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(text));
  }

  Future<void> _search(String text) async {
    final no = ++_requestNo;
    List<AddressItem> found = <AddressItem>[];
    try {
      found = await Api.addresses(text);
    } catch (_) {
      // нет связи или адресная база молчит — покажем «ничего не найдено»
    }
    if (!mounted || no != _requestNo) return;
    setState(() {
      _items = found;
      _searched = true;
      _loading = false;
    });
  }

  List<AddressItem> _recents() {
    return AppState.instance.recents
        .map((r) => AddressItem(
              (r['title'] as String?) ?? '',
              '',
              (r['lat'] as num).toDouble(),
              (r['lon'] as num).toDouble(),
            ))
        .where((a) => a.title.isNotEmpty)
        .toList();
  }

  List<_Entry> _saved() {
    if (!widget.useSaved) return <_Entry>[];
    return AppState.instance.saved.map((a) {
      final icon = a.kind == 'home'
          ? Icons.home_outlined
          : (a.kind == 'work' ? Icons.work_outline : Icons.favorite_border);
      final kind = a.kind == 'fav' ? '' : t(a.kind);
      final label = [kind, a.name].where((x) => x.isNotEmpty).join(' · ');
      return _Entry(AddressItem(a.title, label, a.lat, a.lon), icon);
    }).toList();
  }

  Widget _tile(AddressItem item, IconData icon) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: CircleAvatar(
        backgroundColor: Brand.light,
        child: Icon(icon, size: 18, color: Brand.grey),
      ),
      title: Text(item.title, style: man(15, weight: FontWeight.w600)),
      subtitle: item.sub.isEmpty ? null : Text(item.sub, style: man(13, color: Brand.grey)),
      onTap: () => Navigator.of(context).pop(SearchResult.address(item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showRecents = !_searched && !_loading;
    final list = <_Entry>[];
    if (showRecents) {
      list.addAll(_saved());
      list.addAll(_recents().map((a) => _Entry(a, Icons.history)));
    } else {
      list.addAll(_items.map((a) => _Entry(a, Icons.place_outlined)));
    }
    return Scaffold(
      backgroundColor: Brand.card,
      appBar: AppBar(
        backgroundColor: Brand.card,
        surfaceTintColor: Brand.card,
        title: Text(widget.title ?? t('route'), style: unb(17)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Column(
              children: [
                if (widget.showPickup) ...[
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: Brand.light,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Brand.green, width: 3),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(widget.pickupTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: man(15, weight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                ],
                TextField(
                  controller: _query,
                  autofocus: true,
                  onChanged: _onChanged,
                  textInputAction: TextInputAction.search,
                  style: man(15, weight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: t('search_hint'),
                    prefixIcon: Icon(Icons.search, color: Brand.dark ? Brand.green : Brand.rind),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Brand.dark ? Brand.green : Brand.rind, width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Brand.dark ? Brand.green : Brand.rind, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.allowMap)
          // Яркая кнопка: тёмно-зелёный текст на тёмном фоне почти не читался.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(SearchResult.map()),
                style: FilledButton.styleFrom(
                  backgroundColor: Brand.green,
                  foregroundColor: Colors.white,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.map_outlined, size: 22),
                label: Text(t('pick_on_map'),
                    style: man(15, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ),
          Divider(height: 1, color: Brand.line),
          if (_loading) const LinearProgressIndicator(minHeight: 2, color: Brand.green),
          Expanded(
            child: list.isEmpty
                ? (_searched
                    ? Center(child: Text(t('no_results'), style: man(15, color: Brand.grey)))
                    : const SizedBox.shrink())
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: Brand.line, indent: 76),
                    itemBuilder: (_, i) => _tile(list[i].item, list[i].icon),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Entry {
  _Entry(this.item, this.icon);
  final AddressItem item;
  final IconData icon;
}
