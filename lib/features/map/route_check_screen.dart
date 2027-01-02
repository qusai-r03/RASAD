import '../../core/l10n/ui_language.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/config/city_runtime.dart';
import '../../core/services/report_submission_service.dart';
import '../../models/report_categories.dart';
import 'route_check.dart';
import 'shared_map.dart';
import 'viewer_location.dart';

import 'package:geocoding/geocoding.dart';

class RouteCheckScreen extends StatefulWidget {
  const RouteCheckScreen({
    super.key,
    required this.center,
    required this.viewerId,
    this.location,
    this.locateOnOpen = false,
    this.loader,
    this.showTiles = true,
    this.baseUrl = routingBase,
  });
  final LatLng center;
  final LatLng? location;
  final bool locateOnOpen;
  final String viewerId, baseUrl;
  final Future<List<MapPin>> Function()? loader;
  final bool showTiles;

  @override
  State<RouteCheckScreen> createState() => _RouteCheckScreenState();
}

class _RouteCheckScreenState extends State<RouteCheckScreen> {
  final _controller = MapController();
  final _client = http.Client();
  final _points = <LatLng>[];
  List<CheckedRoute> _results = [];
  int _index = 0;
  bool _busy = false, _drive = false;
  String? _error;
  bool get _hosted => hostedRoutingEnabled && widget.baseUrl.isEmpty;
  bool get _canDrive => _hosted || widget.baseUrl.isNotEmpty;

  Uri get _hostedEndpoint => submissionEndpoint(
    emulator: CityRuntime.useEmulators,
    baseUrl: CityRuntime.apiBaseUrl,
    android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  ).resolve('route-check');

  LatLng? _here;
  bool _moved = false;

  @override
  void initState() {
    super.initState();
    _here = widget.location;
    if (widget.locateOnOpen) _locate();
  }

  Future<void> _locate() async {
    final point = await viewerPosition();
    if (!mounted || point == null) return;
    setState(() => _here = point);
    if (!_moved && _points.isEmpty) _controller.move(point, 13);
  }

  Future<void> _findPlace() async {
    var query = '';
    final place = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.bi('البحث في الأردن', 'Search Jordan')),
        content: TextField(
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.bi('مدينة أو عنوان', 'City or address'),
          ),
          onChanged: (s) => query = s,
          onSubmitted: (s) => Navigator.pop(ctx, s),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.bi('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, query),
            child: Text(context.bi('بحث', 'Search')),
          ),
        ],
      ),
    );
    if (!mounted || place == null || place.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final results = await Geocoding()
          .locationFromAddress('${place.trim()}, Jordan')
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      final point = LatLng(results.first.latitude, results.first.longitude);
      if (!validPoint(point)) throw const FormatException();
      _moved = true;
      _controller.move(point, 12);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = context.bi(
            'تعذر العثور على المكان. حدده على الخريطة.',
            'Place unavailable. Select it on the map.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _client.close();
    super.dispose();
  }

  void _edit(VoidCallback change) {
    if (_busy) return;
    setState(() {
      change();
      _results = [];
      _index = 0;
      _error = null;
    });
  }

  void _add(LatLng p) {
    if (_busy || !validPoint(p)) return;
    if (_points.isNotEmpty && p == _points.last) return;
    _edit(() {
      if (_drive && _points.length == 2) _points.removeLast();
      _points.add(p);
    });
  }

  void _fit() {
    if (_results.isEmpty) return;
    _controller.fitCamera(
      CameraFit.coordinates(
        coordinates: _results[_index].points,
        padding: const EdgeInsets.all(32),
        maxZoom: 17,
      ),
    );
  }

  Future<void> _check() async {
    if (_busy || _points.length < 2) return;
    final points = List<LatLng>.of(_points);
    if (points.first == points.last && (_drive || points.length == 2)) {
      setState(
        () => _error = context.bi(
          'اختر وجهة مختلفة عن نقطة الانطلاق.',
          'Choose a destination different from the starting point.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _results = [];
      _index = 0;
    });
    var failure = context.bi(
      'تعذّر تحديث البلاغات. تحقّق من الاتصال وأعد الفحص.',
      'Unable to refresh reports. Check your connection and try again.',
    );
    try {
      final pins =
          await (widget.loader?.call() ?? loadMap(widget.viewerId, _client));
      if (!mounted) return;
      var paths = [points];
      if (_drive) {
        failure = context.bi(
          'تعذّر حساب مسار القيادة. جرّب نقطتين قرب الطريق أو ارسم المسار يدويًا.',
          'Unable to calculate a driving route. Try two points near a road or draw a manual route.',
        );
        final endpoint = _hosted
            ? _hostedEndpoint
            : routingUri(widget.baseUrl, points.first, points.last);
        final consent = await showDialog<bool>(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: Directionality.of(context),
            child: AlertDialog(
              title: Text(
                context.bi('حساب مسار القيادة', 'Calculate driving route'),
              ),
              content: Text(
                _hosted
                    ? context.bi(
                        'سيُرسل رصد نقطتي الانطلاق والوجهة إلى LocationIQ لحساب المسار. لن يُرسل إلى LocationIQ حسابك أو بيانات البلاغات.',
                        'RASD will send your starting point and destination to LocationIQ to calculate the route. Your account and report data will not be sent to LocationIQ.',
                      )
                    : context.bi(
                        'سيُرسل موقع الانطلاق والوجهة إلى ${endpoint.host} لحساب المسار. لن تُرسل بيانات البلاغات أو حسابك.',
                        'Your starting point and destination will be sent to ${endpoint.host} to calculate the route. Your report and account data will not be sent.',
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(context.bi('إلغاء', 'Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(context.bi('إرسال النقطتين', 'Send both points')),
                ),
              ],
            ),
          ),
        );
        if (!mounted || consent != true) return;
        if (_hosted) {
          final user = FirebaseAuth.instance.currentUser;
          if (user == null || user.uid != widget.viewerId) {
            throw StateError('Session changed');
          }
          final token = await user.getIdToken();
          if (token == null ||
              FirebaseAuth.instance.currentUser?.uid != widget.viewerId) {
            throw StateError('Session changed');
          }
          paths = await hostedDrivingRoutes(
            _client,
            endpoint,
            token,
            points.first,
            points.last,
          );
          if (FirebaseAuth.instance.currentUser?.uid != widget.viewerId) {
            throw StateError('Session changed');
          }
        } else {
          paths = await drivingRoutes(_client, endpoint);
        }
      }
      if (!mounted) return;
      failure = context.bi(
        'تعذّر فحص المسار. تحقّق من النقاط وحاول مجددًا.',
        'Unable to check the route. Check the points and try again.',
      );
      final input = (routes: paths, pins: pins);
      final pairs = paths.fold<int>(
        0,
        (total, path) => total + path.length * pins.length,
      );
      final results = pairs < 5000
          ? checkRoutes(input)
          : await compute(checkRoutes, input);
      if (!mounted) return;
      setState(() => _results = results);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    } on RoutingQuotaException {
      if (mounted) {
        setState(
          () => _error = context.bi(
            'بلغت خدمة التوجيه حد الطلبات. انتظر أو ارسم المسار يدويًا.',
            'Routing request limit reached. Wait or draw a manual route.',
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _list(CheckedRoute route) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Directionality(
        textDirection: Directionality.of(context),
        child: SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: route.issues.length,
            itemBuilder: (_, i) {
              final hit = route.issues[i], p = hit.pin;
              return ListTile(
                leading: Icon(ReportCategories.icon(p.category)),
                title: Text(context.categoryLabel(p.category)),
                subtitle: Text(
                  [
                    localizedMapStatus(context, p.status),
                    p.area,
                    context.bi(
                      '${hit.metres.round()} م عن المسار',
                      '${hit.metres.round()} m from the route',
                    ),
                  ].where((s) => s.isNotEmpty).join(' • '),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _controller.move(p.point, 17);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  String get _hint {
    if (_points.isEmpty) {
      return context.bi(
        'اضغط على الخريطة لتحديد نقطة الانطلاق',
        'Tap the map to select the starting point',
      );
    }
    if (_points.length == 1) {
      return context.bi(
        'اضغط لتحديد ${_drive ? 'الوجهة' : 'النقطة التالية أو الوجهة'}',
        'Tap to select ${_drive ? 'the destination' : 'the next point or destination'}',
      );
    }
    return _drive
        ? context.bi('اضغط لتغيير الوجهة', 'Tap to change the destination')
        : context.bi(
            'آخر نقطة هي الوجهة. أضف نقاطًا لتتبّع منعطفات الطريق.',
            'The last point is the destination. Add points to follow the turns of the route.',
          );
  }

  Widget _summary(CheckedRoute route) {
    final n = route.issues.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_drive && _results.length == 1)
          Text(
            context.bi(
              'لم تُرجع خدمة التوجيه طريقًا بديلًا.',
              'The routing service returned no alternative route.',
            ),
          ),
        if (_results.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < _results.length; i++)
                ChoiceChip(
                  label: Text(
                    context.bi(
                      '${i == 0 ? 'الرئيسي' : 'البديل'} • ${(_results[i].length / 1000).toStringAsFixed(1)} كم • ${_results[i].issues.length} بلاغ',
                      '${i == 0 ? 'Primary' : 'Alternative'} • ${(_results[i].length / 1000).toStringAsFixed(1)} km • ${_results[i].issues.length} reports',
                    ),
                  ),
                  selected: i == _index,
                  onSelected: (_) {
                    setState(() => _index = i);
                    _fit();
                  },
                ),
            ],
          ),
        Material(
          color: n == 0 ? const Color(0xffE4F2F3) : const Color(0xffFFF1CF),
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            textColor: Colors.black87,
            iconColor: Colors.black87,
            leading: Icon(
              n == 0 ? Icons.info_outline : Icons.warning_amber_rounded,
            ),
            title: Text(
              n == 0
                  ? context.bi(
                      'لا توجد بلاغات نشطة ضمن 50 م',
                      'No active reports within 50 m',
                    )
                  : context.bi(
                      'انتبه قبل الخروج • $n بلاغ ضمن 50 م',
                      'Use caution • $n reports within 50 m',
                    ),
            ),
            subtitle: Text(
              n == 0
                  ? context.bi(
                      'قد توجد عوائق لم يُبلّغ عنها.',
                      'Unreported hazards may still exist.',
                    )
                  : context.bi(
                      'اضغط للاطّلاع على البلاغات. قد تكون في شارع مجاور.',
                      'Tap to view reports. They may be on a nearby street.',
                    ),
            ),
            onTap: n == 0 ? null : () => _list(route),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = _results.isEmpty ? null : _results[_index];
    final line = route?.points ?? (_drive ? const <LatLng>[] : _points);
    return Directionality(
      textDirection: Directionality.of(context),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            context.bi(
              'افحص طريقك قبل الخروج',
              'Check your route before leaving',
            ),
            style: const TextStyle(fontSize: 17),
          ),
          actions: [
            IconButton(
              tooltip: context.bi('البحث عن مكان', 'Find place'),
              onPressed: _busy ? null : _findPlace,
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: context.bi('تراجع', 'Undo'),
              onPressed: _busy || _points.isEmpty
                  ? null
                  : () => _edit(_points.removeLast),
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: context.bi('مسح المسار', 'Clear route'),
              onPressed: _busy || _points.isEmpty
                  ? null
                  : () => _edit(_points.clear),
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (ctx, box) => Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: FlutterMap(
                          mapController: _controller,
                          options: MapOptions(
                            initialCenter: widget.center,
                            initialZoom: widget.locateOnOpen ? 7 : 14,
                            onPositionChanged: (_, gesture) {
                              if (gesture) _moved = true;
                            },
                            minZoom: 2,
                            maxZoom: 19,
                            onTap: (_, p) => _add(p),
                          ),
                          children: [
                            if (widget.showTiles)
                              TileLayer(
                                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'com.example.rasd',
                                maxNativeZoom: 19,
                              ),
                            if (line.length >= 2)
                              PolylineLayer(
                                polylines: [
                                  Polyline(
                                    points: line,
                                    color: const Color(0xff0059B2),
                                    strokeWidth: 5,
                                    borderColor: Colors.white,
                                    borderStrokeWidth: 2,
                                  ),
                                ],
                              ),
                            MarkerLayer(
                              markers: [
                                if (route != null)
                                  for (final issue in route.issues)
                                    Marker(
                                      point: issue.pin.point,
                                      width: 36,
                                      height: 36,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        tooltip: context.categoryLabel(
                                          issue.pin.category,
                                        ),
                                        onPressed: () => _list(route),
                                        icon: Icon(
                                          Icons.warning_rounded,
                                          color: Colors.deepOrange.shade800,
                                          size: 30,
                                          shadows: const [
                                            Shadow(
                                              color: Colors.white,
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                for (var i = 0; i < _points.length; i++)
                                  Marker(
                                    point: _points[i],
                                    child: IgnorePointer(
                                      child: i == 0 || i == _points.length - 1
                                          ? CircleAvatar(
                                              backgroundColor: i == 0
                                                  ? const Color(0xff05645D)
                                                  : const Color(0xff172D4C),
                                              child: Icon(
                                                i == 0
                                                    ? Icons.trip_origin
                                                    : Icons.flag,
                                                color: Colors.white,
                                                size: 19,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.circle,
                                              color: Colors.indigo,
                                              size: 12,
                                            ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (widget.showTiles)
                        const Positioned(
                          bottom: 0,
                          left: 0,
                          child: ColoredBox(
                            color: Colors.white,
                            child: Text(
                              '© OpenStreetMap contributors',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ),
                      if (route != null)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Material(
                            shape: const CircleBorder(),
                            child: IconButton(
                              tooltip: context.bi('عرض المسار', 'Show route'),
                              onPressed: _fit,
                              icon: const Icon(Icons.fit_screen),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * .55),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_canDrive)
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              context.bi(
                                'حساب طريق قيادة',
                                'Calculate driving route',
                              ),
                            ),
                            value: _drive,
                            onChanged: _busy
                                ? null
                                : (v) => _edit(() {
                                    _drive = v;
                                    if (v && _points.length > 2) {
                                      _points.removeRange(
                                        1,
                                        _points.length - 1,
                                      );
                                    }
                                  }),
                          ),
                        if (_drive && _hosted)
                          Text(
                            context.bi(
                              'التوجيه بواسطة LocationIQ.com',
                              'Routing by LocationIQ.com',
                            ),
                            style: const TextStyle(fontSize: 12),
                          ),
                        if (route == null)
                          Text(
                            _hint,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        if (!_drive)
                          Text(
                            context.bi(
                              'مسار يدوي تقريبي، لا يتبع الشوارع تلقائيًا.',
                              'Approximate manual route; it does not automatically follow streets.',
                            ),
                            style: const TextStyle(fontSize: 12),
                          ),
                        if (_points.isEmpty && _here != null)
                          TextButton.icon(
                            onPressed: () {
                              _add(_here!);
                              _controller.move(_here!, 15);
                            },
                            icon: const Icon(Icons.my_location),
                            label: Text(
                              context.bi(
                                'ابدأ من موقعي',
                                'Start from my location',
                              ),
                            ),
                          ),
                        if (_error != null)
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (route != null) _summary(route),
                        const SizedBox(height: 6),
                        FilledButton.icon(
                          onPressed: _busy || _points.length < 2
                              ? null
                              : _check,
                          icon: _busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.route),
                          label: Text(
                            _busy
                                ? context.bi('جارٍ الفحص…', 'Checking…')
                                : route == null
                                ? context.bi('فحص الطريق', 'Check route')
                                : context.bi(
                                    'تحديث الفحص',
                                    'Refresh route check',
                                  ),
                          ),
                        ),
                      ],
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
