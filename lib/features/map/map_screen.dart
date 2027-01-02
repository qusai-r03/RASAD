import '../../core/l10n/ui_language.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;

import '../../models/report_categories.dart';
import 'shared_map.dart';
import 'viewer_location.dart';
import 'route_check.dart';
import 'route_check_screen.dart';

class MapScreen extends StatefulWidget {
  final String viewerId;
  final Future<List<MapPin>> Function()? loader;
  final bool showTiles;
  final String? targetReportId;
  const MapScreen({
    super.key,
    required this.viewerId,
    this.loader,
    this.showTiles = true,
    this.targetReportId,
  });
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _client = http.Client();
  final _mapController = MapController();
  final _searchController = TextEditingController();
  final _visible = statusLabels.keys.toSet();
  final _categories = <String>{};
  List<MapPin> _pins = [];
  String? _selectedId;
  String? _pendingTargetId;
  bool _targetUnavailable = false;
  LatLng? _myLocation, _searchedLocation;
  bool _loading = false,
      _failed = false,
      _isSearching = false,
      _isLocating = false,
      _hot = false;
  bool get _filtered =>
      _categories.isNotEmpty ||
      _visible.length != statusLabels.length ||
      _searchController.text.trim().isNotEmpty;
  List<MapPin> get _shown => _pins
      .where(
        (p) => p.matches(
          _visible,
          _categories,
          _searchedLocation == null ? _searchController.text : '',
        ),
      )
      .toList();

  bool _moved = false;
  @override
  void initState() {
    super.initState();
    _pendingTargetId = widget.targetReportId;
    if (widget.loader == null) _startHere();
    _reload();
  }

  Future<void> _startHere() async {
    final here = await viewerPosition();
    if (!mounted || here == null || _isLocating || _myLocation != null) return;
    setState(() => _myLocation = here);
    if (widget.targetReportId == null &&
        !_loading &&
        !_moved &&
        !_filtered &&
        _selectedId == null) {
      _nearby(here);
    }
  }

  void _nearby(LatLng here) {
    final nearby = _pins
        .where((pin) => const DistanceHaversine()(here, pin.point) <= 5000)
        .map((p) => p.point);
    if (nearby.isEmpty) {
      _mapController.move(here, 12);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: [here, ...nearby],
        padding: const EdgeInsets.all(42),
        maxZoom: 13,
      ),
    );
  }

  Future<void> _reload() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
      _targetUnavailable = false;
      _selectedId = null;
      _pins = [];
    });
    try {
      final pins =
          await (widget.loader?.call() ?? loadMap(widget.viewerId, _client));
      if (!mounted) return;
      final targetId = _pendingTargetId;
      final target = pins.where((p) => p.id == targetId).firstOrNull;
      setState(() {
        _pins = pins;
        _loading = false;
        _pendingTargetId = null;
        _targetUnavailable = targetId != null && target == null;
        if (target != null) {
          _visible
            ..clear()
            ..addAll(statusLabels.keys);
          _categories.clear();
          _searchController.clear();
          _searchedLocation = null;
          _selectedId = target.id;
        }
      });
      if (target == null) {
        if (!_moved && !_filtered && _myLocation != null) {
          _nearby(_myLocation!);
        } else if (!_moved) {
          _fit();
        }
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _selectedId == target.id) {
            _mapController.move(target.point, 16);
          }
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  void _fit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_searchedLocation != null) {
        _mapController.move(_searchedLocation!, 13);
        return;
      }
      final points = _shown.map((p) => p.point).toSet();
      if (points.length == 1) {
        _mapController.move(points.first, 15);
      } else if (points.isNotEmpty) {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: points.toList(),
            padding: const EdgeInsets.all(48),
            maxZoom: 16,
          ),
        );
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _reset() {
    setState(() {
      _visible.addAll(statusLabels.keys);
      _categories.clear();
      _selectedId = null;
      _searchController.clear();
      _searchedLocation = null;
    });
    _fit();
  }

  Future<void> _filters() async {
    final statuses = {..._visible}, categories = {..._categories};
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Directionality(
        textDirection: Directionality.of(context),
        child: StatefulBuilder(
          builder: (ctx, update) {
            Widget chips(Map<String, String> labels, Set<String> selected) =>
                Wrap(
                  spacing: 8,
                  children: [
                    for (final e in labels.entries)
                      FilterChip(
                        label: Text(e.value),
                        selected: selected.contains(e.key),
                        onSelected: (on) => update(() {
                          if (on) {
                            selected.add(e.key);
                          } else {
                            selected.remove(e.key);
                          }
                        }),
                      ),
                  ],
                );
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.bi('حالة البلاغ', 'Report status'),
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    chips(localizedMapStatusLabels(context), statuses),
                    const SizedBox(height: 12),
                    Text(
                      context.bi(
                        'التصنيف الرسمي • اتركه فارغًا لعرض الكل',
                        'Official category • Leave empty to show all',
                      ),
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                    chips({
                      for (final key in {
                        ...ReportCategories.current,
                        ..._pins.map((p) => p.category),
                      })
                        key: context.categoryLabel(key),
                    }, categories),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(context.bi('تطبيق', 'Apply')),
                    ),
                    TextButton(
                      onPressed: () => update(() {
                        statuses.addAll(statusLabels.keys);
                        categories.clear();
                      }),
                      child: Text(
                        context.bi(
                          'جميع الحالات والتصنيفات',
                          'All statuses and categories',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() {
      _visible
        ..clear()
        ..addAll(statuses);
      _categories
        ..clear()
        ..addAll(categories);
      _selectedId = null;
    });
    _fit();
  }

  Future<void> _goToMyLocation() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.bi(
                  'يرجى تفعيل خدمة الموقع',
                  'Please enable location services',
                ),
              ),
              action: SnackBarAction(
                label: context.bi('الإعدادات', 'Settings'),
                onPressed: () => Geolocator.openLocationSettings(),
              ),
            ),
          );
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                permission == LocationPermission.deniedForever
                    ? context.bi(
                        'إذن الموقع مرفوض دائمًا. فعّله من إعدادات التطبيق.',
                        'Location permission is permanently denied. Enable it in app settings.',
                      )
                    : context.bi(
                        'تم رفض إذن الموقع. أعد المحاولة للسماح به.',
                        'Location permission denied. Try again to allow access.',
                      ),
              ),
              action: permission == LocationPermission.deniedForever
                  ? SnackBarAction(
                      label: context.bi('الإعدادات', 'Settings'),
                      onPressed: () => Geolocator.openAppSettings(),
                    )
                  : null,
            ),
          );
        }
        return;
      }

      final position = await Geolocator.getCurrentPosition();
      final point = LatLng(position.latitude, position.longitude);
      if (!mounted) return;
      setState(() {
        _searchController.clear();
        _searchedLocation = null;
        _myLocation = point;
        _selectedId = null;
      });
      _mapController.move(point, 16);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.bi(
                'تعذر الحصول على موقعك',
                'Unable to get your location',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _searchLocation() async {
    final query = _searchController.text.trim();
    if (_isSearching || query.isEmpty) return;

    if (_shown.isNotEmpty && _searchedLocation == null) {
      _fit();
      return;
    }
    setState(() => _isSearching = true);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': '$query, الأردن',
        'format': 'json',
        'limit': '1',
        'countrycodes': 'jo',
      });
      final response = await http
          .get(uri, headers: const {'User-Agent': 'RASD Flutter App'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw Exception('search failed');

      final results = jsonDecode(response.body) as List<dynamic>;
      if (results.isEmpty) throw Exception('no result');

      final result = results.first as Map<String, dynamic>;
      final point = LatLng(
        double.parse(result['lat'] as String),
        double.parse(result['lon'] as String),
      );
      if (!mounted || query != _searchController.text.trim()) return;

      setState(() {
        _searchedLocation = point;
        _selectedId = null;
      });
      _mapController.move(point, 12);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.bi('لم يتم العثور على الموقع', 'Location not found'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  @override
  void dispose() {
    _client.close();
    _mapController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _select(MapPin pin) {
    setState(() => _selectedId = pin.id);
    _mapController.move(pin.point, _mapController.camera.zoom);
  }

  Future<void> _choose(List<MapPin> group) async {
    if (group.length == 1) {
      _select(group.first);
      return;
    }
    final pin = await showModalBottomSheet<MapPin>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Directionality(
          textDirection: Directionality.of(context),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: group.length,
            itemBuilder: (_, i) {
              final p = group[i];
              return ListTile(
                leading: Icon(Icons.location_on, color: statusColors[p.status]),
                title: Text(context.categoryLabel(p.category)),
                subtitle: Text(
                  [
                    localizedMapStatus(context, p.status),
                    p.area,
                    p.date,
                  ].where((s) => s.isNotEmpty).join(' • '),
                ),
                onTap: () => Navigator.pop(ctx, p),
              );
            },
          ),
        ),
      ),
    );
    if (mounted && pin != null && _shown.contains(pin)) _select(pin);
  }

  Widget _markers(BuildContext context, List<MapPin> pins) {
    final bounds = MapCamera.of(context).visibleBounds;
    final groups = <LatLng, List<MapPin>>{};
    for (final p in pins) {
      if (bounds.contains(p.point)) (groups[p.point] ??= []).add(p);
    }
    return MarkerLayer(
      markers: [
        if (_myLocation != null)
          Marker(
            point: _myLocation!,
            child: Icon(
              Icons.my_location,
              color: Colors.blue,
              semanticLabel: context.bi('موقعي', 'My location'),
            ),
          ),
        if (_searchedLocation != null)
          Marker(
            point: _searchedLocation!,
            child: Icon(
              Icons.flag,
              color: Colors.deepPurple,
              semanticLabel: context.bi('نتيجة البحث', 'Search result'),
            ),
          ),
        for (final group in groups.values) _marker(group),
      ],
    );
  }

  Marker _marker(List<MapPin> group) {
    final p =
        group.where((p) => p.id == _selectedId).firstOrNull ?? group.first;
    final active = p.id == _selectedId;
    return Marker(
      point: p.point,
      width: 50,
      height: 50,
      child: Semantics(
        label:
            '${context.categoryLabel(p.category)}، ${localizedMapStatus(context, p.status)}',
        button: true,
        selected: active,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _choose(group),
          child: Center(
            child: Badge(
              isLabelVisible: group.length > 1,
              label: Text('${group.length}'),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: active ? 44 : 34,
                height: active ? 44 : 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColors[p.status],
                  border: Border.all(
                    width: active ? 4 : 2,
                    color: active ? Colors.black : Colors.white,
                  ),
                  boxShadow: const [
                    BoxShadow(color: Colors.black38, blurRadius: 5),
                  ],
                ),
                child: Icon(
                  ReportCategories.icon(p.category),
                  size: 20,
                  color: Colors.black87,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _details(MapPin pin) {
    final distance = _myLocation == null
        ? null
        : const DistanceHaversine()(_myLocation!, pin.point);
    return Material(
      elevation: 5,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        leading: Icon(ReportCategories.icon(pin.category)),
        title: Text(
          '${context.categoryLabel(pin.category)} • ${localizedMapStatus(context, pin.status)}',
        ),
        subtitle: Text(
          [
            context.cityLabel(pin.city),
            pin.area.isEmpty
                ? context.bi('منطقة غير محددة', 'Area not specified')
                : pin.area,
            pin.date,
            if (distance != null)
              distance < 1000
                  ? context.bi('${distance.round()} م', '${distance.round()} m')
                  : context.bi(
                      '${(distance / 1000).toStringAsFixed(2)} كم',
                      '${(distance / 1000).toStringAsFixed(2)} km',
                    ),
          ].where((s) => s.isNotEmpty).join(' • '),
        ),
        trailing: IconButton(
          tooltip: context.bi('إغلاق', 'Close'),
          onPressed: () => setState(() => _selectedId = null),
          icon: const Icon(Icons.close),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final selected = shown.where((p) => p.id == _selectedId).firstOrNull;
    return Directionality(
      textDirection: Directionality.of(context),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: IconButton(
            onPressed: () => context.go('/dashboard'),
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(context.bi('خريطة البلاغات', 'Reports map')),
          actions: [
            if (routeCheckEnabled)
              IconButton(
                tooltip: context.bi(
                  'افحص طريقك قبل الخروج',
                  'Check your route before leaving',
                ),
                icon: const Icon(Icons.route_outlined),
                onPressed: () {
                  final screen = RouteCheckScreen(
                    center: _mapController.camera.center,
                    location: _myLocation,
                    locateOnOpen: _myLocation == null && widget.loader == null,
                    viewerId: widget.viewerId,
                    loader: widget.loader,
                    showTiles: widget.showTiles,
                  );
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => screen));
                },
              ),
            IconButton(
              tooltip: context.bi('تحديث', 'Refresh'),
              onPressed: _loading ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: context.bi('تصفية', 'Filter'),
              onPressed: _filters,
              icon: Badge(
                isLabelVisible: _filtered,
                child: const Icon(Icons.tune),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) {
                    setState(() {
                      _selectedId = null;
                      _searchedLocation = null;
                    });
                    _fit();
                  },
                  onSubmitted: (_) => _searchLocation(),
                  decoration: InputDecoration(
                    hintText: context.bi(
                      'ابحث عن مدينة أو منطقة أو تصنيف',
                      'Search city, area or category',
                    ),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_filtered)
                          IconButton(
                            tooltip: context.bi(
                              'مسح البحث والفلاتر',
                              'Clear search and filters',
                            ),
                            onPressed: _reset,
                            icon: const Icon(Icons.clear),
                          ),
                        IconButton(
                          tooltip: context.bi(
                            'بحث عن مكان في الأردن عبر OpenStreetMap',
                            'Search for a place in Jordan using OpenStreetMap',
                          ),
                          onPressed: _isSearching ? null : _searchLocation,
                          icon: Icon(
                            _isSearching
                                ? Icons.hourglass_top
                                : Icons.travel_explore,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 12,
                  children: [
                    for (final e in statusLabels.entries)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            color: statusColors[e.key],
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            localizedMapStatus(context, e.key),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_targetUnavailable)
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      context.bi(
                        'البلاغ المطلوب غير متاح على الخريطة',
                        'The requested report is unavailable on the map',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              if (_failed || (!_loading && shown.isEmpty))
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _failed
                              ? context.bi(
                                  'تعذّر تحميل البلاغات',
                                  'Unable to load reports',
                                )
                              : _pins.isEmpty
                              ? context.bi(
                                  'لا توجد بلاغات مقبولة للعرض',
                                  'No approved reports to display',
                                )
                              : context.bi(
                                  'لا توجد نتائج مطابقة',
                                  'No matching results',
                                ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (_failed || _filtered)
                        TextButton(
                          onPressed: _failed ? _reload : _reset,
                          child: Text(
                            _failed
                                ? context.bi('إعادة المحاولة', 'Retry')
                                : context.bi('عرض الكل', 'Show all'),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: const LatLng(31.3, 36.4),
                          initialZoom: 7,
                          onPositionChanged: (_, gesture) {
                            if (gesture) _moved = true;
                          },
                          minZoom: 2,
                          maxZoom: 19,
                          onTap: (_, point) =>
                              setState(() => _selectedId = null),
                        ),
                        children: [
                          if (widget.showTiles)
                            TileLayer(
                              urlTemplate: _hot
                                  ? 'https://tile.openstreetmap.fr/hot/{z}/{x}/{y}.png'
                                  : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'com.example.rasd',
                              maxNativeZoom: 19,
                            ),
                          Builder(builder: (ctx) => _markers(ctx, shown)),
                        ],
                      ),
                    ),
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      bottom: 18,
                      child: SingleChildScrollView(
                        child: Material(
                          elevation: 2,
                          borderRadius: BorderRadius.circular(14),
                          child: Column(
                            children: [
                              IconButton(
                                tooltip: context.bi('موقعي', 'My location'),
                                onPressed: _isLocating ? null : _goToMyLocation,
                                icon: Icon(
                                  _isLocating
                                      ? Icons.hourglass_top
                                      : Icons.my_location,
                                ),
                              ),
                              IconButton(
                                tooltip: context.bi(
                                  'تغيير طبقة الخريطة',
                                  'Change map layer',
                                ),
                                onPressed: () => setState(() => _hot = !_hot),
                                icon: const Icon(Icons.layers_outlined),
                              ),
                              IconButton(
                                tooltip: context.bi(
                                  'عرض النتائج',
                                  'Show results',
                                ),
                                onPressed: shown.isEmpty
                                    ? null
                                    : () => _choose(shown),
                                icon: Badge.count(
                                  count: shown.length,
                                  child: const Icon(Icons.list),
                                ),
                              ),
                              IconButton(
                                tooltip: context.bi(
                                  'إظهار كل العلامات',
                                  'Show all markers',
                                ),
                                onPressed: _fit,
                                icon: const Icon(Icons.fit_screen),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      bottom: 0,
                      left: 0,
                      child: ColoredBox(
                        color: Colors.white,
                        child: Text(
                          '© OpenStreetMap contributors',
                          style: TextStyle(fontSize: 11, color: Colors.black87),
                        ),
                      ),
                    ),
                    if (selected != null)
                      Positioned(
                        bottom: 22,
                        left: 10,
                        right: 10,
                        child: _details(selected),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
