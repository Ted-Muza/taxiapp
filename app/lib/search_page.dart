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
  const SearchPage({super.key, required this.pickupTitle});
  final String pickupTitle;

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
    final list = showRecents ? _recents() : _items;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Text(t('route'), style: unb(17)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Column(
              children: [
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
                TextField(
                  controller: _query,
                  autofocus: true,
                  onChanged: _onChanged,
                  textInputAction: TextInputAction.search,
                  style: man(15, weight: FontWeight.w600),
                  decoration: InputDecoration(
                    hintText: t('search_hint'),
                    prefixIcon: const Icon(Icons.search, color: Brand.rind),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Brand.rind, width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Brand.rind, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: const CircleAvatar(
              backgroundColor: Brand.successBg,
              child: Icon(Icons.map_outlined, size: 18, color: Brand.rind),
            ),
            title: Text(t('pick_on_map'),
                style: man(15, weight: FontWeight.w700, color: Brand.rind)),
            onTap: () => Navigator.of(context).pop(SearchResult.map()),
          ),
          const Divider(height: 1, color: Brand.line),
          if (_loading) const LinearProgressIndicator(minHeight: 2, color: Brand.green),
          Expanded(
            child: list.isEmpty
                ? (_searched
                    ? Center(child: Text(t('no_results'), style: man(15, color: Brand.grey)))
                    : const SizedBox.shrink())
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Brand.line, indent: 76),
                    itemBuilder: (_, i) => _tile(
                        list[i], showRecents ? Icons.history : Icons.place_outlined),
                  ),
          ),
        ],
      ),
    );
  }
}
