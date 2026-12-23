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

class RouteCheckScreen extends StatefulWidget {
  const RouteCheckScreen({
    super.key,
    required this.center,
    required this.viewerId,
    this.location,
    this.loader,
    this.showTiles = true,
    this.baseUrl = routingBase,
  });
  final LatLng center;
  final LatLng? location;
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
      setState(() => _error = 'اختر وجهة مختلفة عن نقطة الانطلاق.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _results = [];
      _index = 0;
    });
    var failure = 'تعذّر تحديث البلاغات. تحقّق من الاتصال وأعد الفحص.';
    try {
      final pins =
          await (widget.loader?.call() ?? loadMap(widget.viewerId, _client));
      if (!mounted) return;
      var paths = [points];
      if (_drive) {
        failure = 'تعذّر حساب مسار القيادة. جرّب نقطتين قرب الطريق أو ارسم المسار يدويًا.';
        final endpoint = _hosted
            ? _hostedEndpoint
            : routingUri(widget.baseUrl, points.first, points.last);
        final consent = await showDialog<bool>(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('حساب مسار القيادة'),
              content: Text(
                _hosted
                    ? 'سيُرسل رصد نقطتي الانطلاق والوجهة إلى LocationIQ لحساب المسار. لن يُرسل إلى LocationIQ حسابك أو بيانات البلاغات.'
                    : 'سيُرسل موقع الانطلاق والوجهة إلى ${endpoint.host} لحساب المسار. لن تُرسل بيانات البلاغات أو حسابك.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('إرسال النقطتين'),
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
          if (token == null || FirebaseAuth.instance.currentUser?.uid != widget.viewerId) {
            throw StateError('Session changed');
          }
          paths = await hostedDrivingRoutes(
            _client, endpoint, token, points.first, points.last,
          );
          if (FirebaseAuth.instance.currentUser?.uid != widget.viewerId) {
            throw StateError('Session changed');
          }
        } else {
          paths = await drivingRoutes(_client, endpoint);
        }
      }
      if (!mounted) return;
      failure = 'تعذّر فحص المسار. تحقّق من النقاط وحاول مجددًا.';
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
      if (mounted) setState(() => _error = 'بلغت خدمة التوجيه حد الطلبات. انتظر أو ارسم المسار يدويًا.');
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
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: route.issues.length,
            itemBuilder: (_, i) {
              final hit = route.issues[i], p = hit.pin;
              return ListTile(
                leading: Icon(ReportCategories.icon(p.category)),
                title: Text(ReportCategories.label(p.category)),
                subtitle: Text(
                  [
                    statusLabels[p.status]!,
                    p.area,
                    '${hit.metres.round()} م عن المسار',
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
    if (_points.isEmpty) return 'اضغط على الخريطة لتحديد نقطة الانطلاق';
    if (_points.length == 1) {
      return 'اضغط لتحديد ${_drive ? 'الوجهة' : 'النقطة التالية أو الوجهة'}';
    }
    return _drive
        ? 'اضغط لتغيير الوجهة'
        : 'آخر نقطة هي الوجهة. أضف نقاطًا لتتبّع منعطفات الطريق.';
  }

  Widget _summary(CheckedRoute route) {
    final n = route.issues.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_drive && _results.length == 1)
          const Text('لم تُرجع خدمة التوجيه طريقًا بديلًا.'),
        if (_results.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < _results.length; i++)
                ChoiceChip(
                  label: Text(
                    '${i == 0 ? 'الرئيسي' : 'البديل'} • ${(_results[i].length / 1000).toStringAsFixed(1)} كم • ${_results[i].issues.length} بلاغ',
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
                  ? 'لا توجد بلاغات نشطة ضمن 50 م'
                  : 'انتبه قبل الخروج • $n بلاغ ضمن 50 م',
            ),
            subtitle: Text(
              n == 0
                  ? 'قد توجد عوائق لم يُبلّغ عنها.'
                  : 'اضغط للاطّلاع على البلاغات. قد تكون في شارع مجاور.',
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
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'افحص طريقك قبل الخروج',
            style: TextStyle(fontSize: 17),
          ),
          actions: [
            IconButton(
              tooltip: 'تراجع',
              onPressed: _busy || _points.isEmpty
                  ? null
                  : () => _edit(_points.removeLast),
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: 'مسح المسار',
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
                            initialZoom: 14,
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
                                        tooltip: ReportCategories.label(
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
                              tooltip: 'عرض المسار',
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
                            title: const Text('حساب طريق قيادة'),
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
                          const Text('التوجيه بواسطة LocationIQ.com', style: TextStyle(fontSize: 12)),
                        if (route == null)
                          Text(
                            _hint,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        if (!_drive)
                          const Text(
                            'مسار يدوي تقريبي، لا يتبع الشوارع تلقائيًا.',
                            style: TextStyle(fontSize: 12),
                          ),
                        if (_points.isEmpty && widget.location != null)
                          TextButton.icon(
                            onPressed: () {
                              _add(widget.location!);
                              _controller.move(widget.location!, 15);
                            },
                            icon: const Icon(Icons.my_location),
                            label: const Text('ابدأ من موقعي'),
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
                                ? 'جارٍ الفحص…'
                                : route == null
                                ? 'فحص الطريق'
                                : 'تحديث الفحص',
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
