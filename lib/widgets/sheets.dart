import 'dart:async';

import 'package:flutter/material.dart';

import '../models/report.dart';
import '../services/search_service.dart';
import '../services/favorites.dart';
import '../utils/format.dart';
import '../utils/geo.dart';
import '../l10n.dart';

/// Full-screen "Where to?" search. Pops with the chosen [Place].
class SearchPage extends StatefulWidget {
  final SearchService search;
  final LatLng? near;
  final List<Place> recent;
  const SearchPage(
      {super.key, required this.search, this.near, this.recent = const []});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Place> _results = [];
  bool _loading = false;
  String? _error;

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
  }

  Future<void> _run(String q) async {
    if (q.trim().length < 2) {
      setState(() {
        _results = [];
        _error = null;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final r = await widget.search.search(q, near: widget.near);
      if (!mounted || _controller.text != q) return;
      setState(() {
        _results = r;
        _error = r.isEmpty ? tr('لا توجد نتائج', 'No results') : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = tr('تعذّر البحث. تحقق من الاتصال.', 'Search failed. Check your connection.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showRecent = _controller.text.trim().isEmpty;
    final favs = showRecent ? Favorites.items : const <Place>[];
    final items = showRecent
        ? [...favs, ...widget.recent.where((r) => !Favorites.contains(r))]
        : _results;
    return Directionality(
      textDirection: L10n.ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _run,
          decoration: InputDecoration(
            hintText: tr('إلى أين؟ ابحث عن مكان أو شارع', 'Where to? Search a place or street'),
            border: InputBorder.none,
          ),
          style: const TextStyle(fontSize: 18),
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                setState(() => _results = []);
              },
            ),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: _error != null && !showRecent
          ? Center(child: Text(_error!))
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final p = items[i];
                return ListTile(
                  leading: Icon(p.source == 'favorite'
                      ? Icons.star
                      : showRecent
                      ? Icons.history
                      : (p.source == 'osm-local' ? Icons.location_city : Icons.place)),
                  title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: p.address.isEmpty
                      ? null
                      : Text(p.address,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: widget.near == null
                      ? null
                      : Text(formatDistance(haversine(widget.near!, p.location))),
                  onTap: () => Navigator.of(context).pop(p),
                );
              },
            ),
      ),
    );
  }
}

/// Grid of report types; pops with the chosen [ReportType].
Future<ReportType?> showReportSheet(BuildContext context) {
  return showModalBottomSheet<ReportType>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('ماذا ترى؟', 'What do you see?'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final t in ReportType.values)
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(context).pop(t),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Color(t.color),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(t.emoji, style: const TextStyle(fontSize: 34)),
                          const SizedBox(height: 6),
                          Text(t.label,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Details for a tapped report, with thumbs up / down.
Future<bool?> showReportDetails(BuildContext context, Report r) {
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(r.type.emoji, style: const TextStyle(fontSize: 44)),
            Text(r.type.label,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('${tr('أُبلغ عنه', 'Reported')} ${timeAgo(r.createdAt)} · 👍 ${r.upvotes}',
                style: TextStyle(color: Colors.grey[700])),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.thumb_down),
                    label: Text(tr('غير موجود', 'Not there')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.thumb_up),
                    label: Text(tr('ما زال موجوداً', 'Still there')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
