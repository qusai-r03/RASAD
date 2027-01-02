import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/l10n/ui_language.dart';
import '../../models/report_categories.dart';
import 'nearby_order.dart';
import 'route_check.dart';
import 'shared_map.dart';
import 'viewer_location.dart';

class ExploreReports extends StatefulWidget {
  const ExploreReports({
    super.key,
    required this.viewerId,
    this.loader,
    this.locate = viewerPosition,
    this.cityFor = viewerCity,
  });
  final String viewerId;
  final Future<List<MapPin>> Function()? loader;
  final Future<LatLng?> Function() locate;
  final Future<String?> Function(LatLng) cityFor;

  @override
  State<ExploreReports> createState() => _ExploreReportsState();
}

class _ExploreReportsState extends State<ExploreReports>
    with WidgetsBindingObserver {
  final _client = http.Client();
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<({MapPin pin, double? metres})> _rows = [];
  List<MapPin> _pins = [];
  LatLng? _here;
  String? _city;
  bool _loading = true, _locating = true, _failed = false;
  int _version = 0;
  String _status = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_loading &&
        !_locating &&
        ModalRoute.of(context)?.isCurrent == true) {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client.close();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _rank() {
    _rows = byDistance(_pins, _here, (pin) => pin.point, (pin) => pin.date);
  }

  Future<void> _position(int version) async {
    final point = await widget.locate();
    if (!mounted || version != _version) return;
    setState(() {
      _here = point;
      _locating = false;
      _rank();
    });
    if (point == null) return;
    final label = await widget.cityFor(point);
    if (mounted && version == _version) setState(() => _city = label);
  }

  Future<void> _refresh() async {
    final version = ++_version;
    setState(() {
      _loading = _locating = true;
      _failed = false;
      _city = null;
      _here = null;
      _pins = [];
      _rows = [];
    });
    _position(version);
    try {
      final pins =
          await (widget.loader?.call() ?? loadMap(widget.viewerId, _client));
      if (!mounted || version != _version) return;
      setState(() {
        _pins = pins;
        _rank();
        _loading = false;
      });
    } catch (_) {
      if (!mounted || version != _version) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _filter() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  String _distance(double metres) => metres < 1000
      ? context.bi('${metres.round()} م', '${metres.round()} m')
      : context.bi(
          '${(metres / 1000).toStringAsFixed(1)} كم',
          '${(metres / 1000).toStringAsFixed(1)} km',
        );

  @override
  Widget build(BuildContext context) {
    final statuses = _status.isEmpty ? statusLabels.keys.toSet() : {_status};
    final rows = _rows
        .where((r) => r.pin.matches(statuses, {}, _search.text))
        .toList();
    final location = _locating
        ? context.bi('جارٍ تحديد موقعك…', 'Finding your location…')
        : _here == null
        ? context.bi(
            'كل المدن · فعّل الموقع للترتيب حسب المسافة',
            'All cities · Enable location to sort by distance',
          )
        : [
            context.cityLabel(_city),
            context.bi('الأقرب إليك أولاً', 'Nearest first'),
          ].where((s) => s.isNotEmpty).join(' · ');
    return Scaffold(
      appBar: AppBar(
        title: Text(context.bi('استكشف', 'Explore')),
        actions: [
          TextButton(
            onPressed: () => context.go('/reports?view=mine'),
            child: Text(context.bi('بلاغاتي', 'My reports')),
          ),
          IconButton(
            onPressed: _loading ? null : _refresh,
            tooltip: context.bi('تحديث', 'Refresh'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => _filter(),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      isDense: true,
                      hintText: context.bi(
                        'ابحث عن مدينة أو منطقة أو تصنيف',
                        'Search city, area or category',
                      ),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _search.clear();
                                _filter();
                              },
                            ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final status in ['', ...statusLabels.keys])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            selected: _status == status,
                            label: Text(
                              status.isEmpty
                                  ? context.bi('الكل', 'All')
                                  : localizedMapStatus(context, status),
                            ),
                            onSelected: (_) {
                              _status = status;
                              _filter();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          location,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (routeCheckEnabled)
                        TextButton.icon(
                          onPressed: () => context.push('/route-check'),
                          icon: const Icon(Icons.route_outlined),
                          label: Text(context.bi('افحص طريقك', 'Check route')),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _failed
                      ? Center(
                          child: TextButton(
                            onPressed: _refresh,
                            child: Text(
                              context.bi(
                                'تعذر تحميل البلاغات. أعد المحاولة',
                                'Could not load reports. Retry',
                              ),
                            ),
                          ),
                        )
                      : rows.isEmpty
                      ? Center(
                          child: Text(
                            context.bi(
                              'لا توجد بلاغات معتمدة مطابقة',
                              'No matching approved reports',
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _refresh,
                          child: ListView.separated(
                            controller: _scroll,
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: rows.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                            ),
                            itemBuilder: (_, index) {
                              final row = rows[index], pin = row.pin;
                              return ListTile(
                                key: ValueKey(pin.id),
                                leading: Icon(
                                  ReportCategories.icon(pin.category),
                                ),
                                title: Text(
                                  context.categoryLabel(pin.category),
                                ),
                                subtitle: Text(
                                  [
                                    context.cityLabel(pin.city),
                                    pin.area,
                                    localizedMapStatus(context, pin.status),
                                    pin.date,
                                  ].where((s) => s.isNotEmpty).join(' • '),
                                ),
                                trailing: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.map_outlined),
                                    if (row.metres != null)
                                      Text(
                                        _distance(row.metres!),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium,
                                      ),
                                  ],
                                ),
                                onTap: () =>
                                    context.go(reportMapLocation(pin.id)),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
