import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:latlong2/latlong.dart' hide Path;
import '../core/theme/ngam_surface_tokens.dart';
import 'glass_nav_button.dart';
import 'glass_toast.dart';
import 'ngam_maps_dialog.dart';
import 'glass_bottom_sheet.dart';

enum MapLayerType {
  voyager,         // CARTO Voyager (Standard Street Map - clean & light like Grab)
  darkMatter,      // CARTO Dark Matter (Dark Street Map)
  osm,             // OpenStreetMap Standard (Community Map)
  satelliteEsri,   // Esri World Imagery (High-res satellite photos)
}

class MapPickerScreen extends StatefulWidget {
  final LatLng? initialLocation;

  const MapPickerScreen({super.key, this.initialLocation});

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  LatLng _currentCenter = const LatLng(3.140853, 101.693207); // Default KL
  LatLng? _userGpsLocation;
  bool _isLocating = false;
  MapLayerType _currentLayer = MapLayerType.darkMatter;
  bool _layerInitialized = false;
  late AnimationController _pulseController;

  // Search Autocomplete State
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;

  // Live Reverse Geocoding State (Grab-style)
  String _currentAddressTitle = 'map_picker.loading_address'.tr();
  String _currentAddressSubtitle = 'map_picker.searching_details'.tr();
  bool _isReverseGeocoding = false;
  Timer? _reverseGeocodeDebounce;

  @override
  void initState() {
    super.initState();
    if (widget.initialLocation != null) {
      _currentCenter = widget.initialLocation!;
    }

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _scheduleReverseGeocode(_currentCenter);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialLocation == null) {
        _locateMe(isAuto: true);
      } else {
        _fetchInitialGps();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_layerInitialized) {
      _layerInitialized = true;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      _currentLayer = isDark ? MapLayerType.darkMatter : MapLayerType.voyager;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _searchDebounce?.cancel();
    _reverseGeocodeDebounce?.cancel();
    super.dispose();
  }

  Future<void> _fetchInitialGps() async {
    try {
      Position? pos;
      if (!kIsWeb) {
        try {
          pos = await Geolocator.getLastKnownPosition();
        } catch (_) {}
      }
      if (pos == null) {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) return;
        final permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 8),
            ),
          );
        }
      }
      if (pos != null && mounted) {
        setState(() {
          _userGpsLocation = LatLng(pos!.latitude, pos.longitude);
        });
      }
    } catch (_) {}
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    if (hasGesture) {
      setState(() {
        _currentCenter = camera.center;
      });
      _scheduleReverseGeocode(camera.center);
    }
  }

  void _scheduleReverseGeocode(LatLng target) {
    _reverseGeocodeDebounce?.cancel();
    _reverseGeocodeDebounce = Timer(const Duration(milliseconds: 400), () async {
      if (!mounted) return;
      setState(() => _isReverseGeocoding = true);
      try {
        final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=${target.latitude}&lon=${target.longitude}&format=json&addressdetails=1',
        );
        final res = await http
            .get(
              uri,
              headers: kIsWeb ? null : const {'User-Agent': 'NgamBusiness/1.0 (contact@ngam.dev)'},
            )
            .timeout(const Duration(seconds: 4));

        if (res.statusCode == 200 && mounted) {
          final data = json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
          final addr = data['address'] as Map<String, dynamic>? ?? {};
          final name = data['name']?.toString() ?? '';
          final road = addr['road']?.toString() ?? addr['suburb']?.toString() ?? '';
          final houseNumber = addr['house_number']?.toString() ?? '';
          final city = addr['city'] ?? addr['town'] ?? addr['county'] ?? '';
          final state = addr['state'] ?? '';

          String title = '';
          if (houseNumber.isNotEmpty && road.isNotEmpty) {
            title = '$houseNumber, $road';
          } else if (road.isNotEmpty) {
            title = 'map_picker.near_road'.tr(args: [road]);
          } else if (name.isNotEmpty) {
            title = name;
          } else {
            title = 'map_picker.selected_location'.tr();
          }

          final subtitleParts = [
            if (addr['suburb'] != null && addr['suburb'] != road) addr['suburb'],
            if (city.toString().isNotEmpty) city,
            if (state.toString().isNotEmpty) state,
          ];
          final subtitle = subtitleParts.isNotEmpty
              ? subtitleParts.join(', ')
              : '${target.latitude.toStringAsFixed(4)}, ${target.longitude.toStringAsFixed(4)}';

          setState(() {
            _currentAddressTitle = title;
            _currentAddressSubtitle = subtitle;
            _isReverseGeocoding = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _currentAddressTitle = 'map_picker.selected_location'.tr();
            _currentAddressSubtitle = 'GPS: ${_currentCenter.latitude.toStringAsFixed(4)}, ${_currentCenter.longitude.toStringAsFixed(4)}';
            _isReverseGeocoding = false;
          });
        }
      }
    });
  }

  Future<void> _onSearchChanged(String query) async {
    _searchDebounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.length < 3) {
      if (_searchResults.isNotEmpty) {
        setState(() => _searchResults = []);
      }
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      setState(() => _isSearching = true);
      try {
        final results = <Map<String, dynamic>>[];

        // 1. Enjin Utama: Nominatim OpenStreetMap Malaysia
        try {
          final nomUri = Uri.parse(
            'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(trimmed)}&format=json&addressdetails=1&limit=5&countrycodes=my',
          );
          final nomRes = await http
              .get(
                nomUri,
                headers: kIsWeb ? null : const {'User-Agent': 'NgamBusiness/1.0 (contact@ngam.dev)'},
              )
              .timeout(const Duration(seconds: 3));

          if (nomRes.statusCode == 200) {
            final list = json.decode(utf8.decode(nomRes.bodyBytes)) as List? ?? [];
            for (final item in list) {
              final lat = double.tryParse(item['lat']?.toString() ?? '') ?? 0.0;
              final lon = double.tryParse(item['lon']?.toString() ?? '') ?? 0.0;
              final name = item['name']?.toString() ?? '';
              final displayName = item['display_name']?.toString() ?? '';
              final addr = item['address'] as Map<String, dynamic>? ?? {};
              final subtitle = [
                addr['road'] ?? addr['suburb'],
                addr['city'] ?? addr['town'] ?? addr['county'],
                addr['state'],
              ].where((p) => p != null && p.toString().isNotEmpty).join(', ');

              if (lat != 0.0 && lon != 0.0) {
                results.add({
                  'title': name.isNotEmpty ? name : (subtitle.isNotEmpty ? subtitle : displayName),
                  'subtitle': subtitle.isNotEmpty ? subtitle : displayName,
                  'lat': lat,
                  'lng': lon,
                });
              }
            }
          }
        } catch (_) {}

        // 2. Sandaran (Fallback): Photon Komoot
        if (results.isEmpty) {
          try {
            final uri = Uri.parse(
              'https://photon.komoot.io/api/?q=${Uri.encodeComponent(trimmed)}&limit=5&lat=${_currentCenter.latitude}&lon=${_currentCenter.longitude}',
            );
            final response = await http.get(uri).timeout(const Duration(seconds: 3));
            if (response.statusCode == 200) {
              final data = json.decode(utf8.decode(response.bodyBytes));
              final features = data['features'] as List? ?? [];
              for (final f in features) {
                final props = f['properties'] as Map<String, dynamic>? ?? {};
                final geom = f['geometry'] as Map<String, dynamic>? ?? {};
                final coords = geom['coordinates'] as List? ?? [];
                if (coords.length >= 2) {
                  final lon = (coords[0] as num).toDouble();
                  final lat = (coords[1] as num).toDouble();
                  final name = props['name'] ?? props['street'] ?? '';
                  final parts = [
                    props['street'],
                    props['city'] ?? props['county'],
                    props['state'],
                  ].where((p) => p != null && p.toString().isNotEmpty && p != name).join(', ');

                  results.add({
                    'title': name.isNotEmpty ? name : (parts.isNotEmpty ? parts : 'map_picker.location_fallback'.tr()),
                    'subtitle': parts,
                    'lat': lat,
                    'lng': lon,
                  });
                }
              }
            }
          } catch (_) {}
        }

        if (mounted) {
          setState(() {
            _searchResults = results;
            _isSearching = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _isSearching = false);
      }
    });
  }

  void _selectSearchResult(Map<String, dynamic> result) {
    final lat = result['lat'] as double;
    final lng = result['lng'] as double;
    final target = LatLng(lat, lng);
    setState(() {
      _currentCenter = target;
      _searchResults = [];
      _searchController.text = result['title'] as String;
    });
    _searchFocusNode.unfocus();
    _mapController.move(target, 17.0);
    _scheduleReverseGeocode(target);
    showGlassToast(context, 'Peta dialihkan ke: ${result['title']}');
  }

  String _getTileUrl() {
    switch (_currentLayer) {
      case MapLayerType.voyager:
        return 'https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
      case MapLayerType.darkMatter:
        return 'https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
      case MapLayerType.osm:
        return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
      case MapLayerType.satelliteEsri:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
    }
  }

  Future<void> _locateMe({bool isAuto = false}) async {
    setState(() => _isLocating = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted && !isAuto) {
          showGlassToast(context, 'business_profile.gps_service_disabled'.tr(), isError: true);
          if (!kIsWeb) {
            try {
              await Geolocator.openLocationSettings();
            } catch (_) {}
          }
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted && !isAuto) {
            showGlassToast(context, 'business_profile.gps_permission_denied'.tr(), isError: true);
          }
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        if (mounted && !isAuto) {
          showGlassToast(context, 'business_profile.gps_permission_permanent'.tr(), isError: true);
          if (!kIsWeb) {
            try {
              await Geolocator.openAppSettings();
            } catch (_) {}
          }
        }
        return;
      }

      // Check last known position first as quick fallback (not supported on Web)
      Position? lastKnown;
      if (!kIsWeb) {
        try {
          lastKnown = await Geolocator.getLastKnownPosition();
          if (lastKnown != null && mounted) {
            final loc = LatLng(lastKnown.latitude, lastKnown.longitude);
            setState(() {
              _userGpsLocation = loc;
              _currentCenter = loc;
            });
            _mapController.move(loc, 17.0);
            _scheduleReverseGeocode(loc);
          }
        } catch (_) {}
      }

      Position? currentPos;
      try {
        currentPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (_) {
        try {
          // Fallback to low accuracy (uses Wi-Fi/network location on Web & indoors)
          currentPos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
        } catch (_) {
          currentPos = lastKnown;
        }
      }

      if (currentPos == null) {
        if (mounted && !isAuto) {
          showGlassToast(context, 'business_profile.gps_drag_fallback'.tr(), isError: true);
        }
        return;
      }

      final loc = LatLng(currentPos.latitude, currentPos.longitude);
      if (mounted) {
        setState(() {
          _userGpsLocation = loc;
          _currentCenter = loc;
        });
        _mapController.move(loc, 17.0);
        _scheduleReverseGeocode(loc);
      }

      if (mounted && !isAuto) {
        showGlassToast(context, 'business_profile.gps_success_toast'.tr(args: [
          currentPos.latitude.toStringAsFixed(4),
          currentPos.longitude.toStringAsFixed(4),
        ]));
      }
    } catch (e) {
      if (mounted && !isAuto) {
        showGlassToast(context, 'business_profile.gps_drag_fallback'.tr(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  void _showLayerSelector() {
    showGlassModalBottomSheet(
      context: context,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Pilih Jenis Peta',
                    style: TextStyle(
                      color: Color(0xFF1C1C1E),
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00B14F).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Grab Style',
                      style: TextStyle(color: Color(0xFF00B14F), fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Tukar pandangan peta satelit bergambar atau jalan standard mengikut keselesaan anda.',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
              const SizedBox(height: 18),

              // Voyager Option (Default Grab Style)
              _buildLayerOption(
                type: MapLayerType.voyager,
                title: 'Peta Jalan Bersih CARTO Voyager',
                subtitle: 'Gaya Grab: Peta jalan cerah, bersih & mudah dibaca',
                icon: HugeIcons.strokeRoundedMapsLocation01,
                badge: 'Disyorkan',
              ),
              const SizedBox(height: 10),

              // OpenStreetMap Standard Option
              _buildLayerOption(
                type: MapLayerType.osm,
                title: 'Peta Komuniti OpenStreetMap',
                subtitle: 'Peta jalan standard komuniti dunia (100% percuma & sah)',
                icon: HugeIcons.strokeRoundedGlobe02,
              ),
              const SizedBox(height: 10),

              // Dark Matter Option
              _buildLayerOption(
                type: MapLayerType.darkMatter,
                title: 'Peta Jalan Gelap CARTO Dark',
                subtitle: 'Peta kontras tinggi tema gelap moden',
                icon: HugeIcons.strokeRoundedMoon02,
              ),
              const SizedBox(height: 10),

              // Pure Satellite (Esri)
              _buildLayerOption(
                type: MapLayerType.satelliteEsri,
                title: 'Satelit Foto Udara Esri',
                subtitle: 'Foto satelit fotografi resolusi tinggi',
                icon: HugeIcons.strokeRoundedEarth,
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLayerOption({
    required MapLayerType type,
    required String title,
    required String subtitle,
    required dynamic icon,
    String? badge,
  }) {
    final isSelected = _currentLayer == type;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          setState(() => _currentLayer = type);
          Navigator.pop(context);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF00B14F).withValues(alpha: 0.1)
                : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? const Color(0xFF00B14F) : Colors.grey.shade200,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF00B14F).withValues(alpha: 0.2)
                      : Colors.grey.shade200,
                  shape: BoxShape.circle,
                ),
                child: HugeIcon(
                  icon: icon,
                  color: isSelected ? const Color(0xFF00B14F) : Colors.grey.shade700,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: TextStyle(
                              color: const Color(0xFF1C1C1E),
                              fontSize: 13,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00B14F),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              badge,
                              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                const HugeIcon(icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                  color: Color(0xFF00B14F),
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        GlassNavButton.safeNavBack(context, fallbackRoute: '/business-profile');
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
        ),
        child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            // ── 1. Full Screen Map (Edge-to-Edge) ─────────────
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentCenter,
                initialZoom: 16.5,
                initialRotation: 0.0,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (tapPosition, point) {
                  setState(() {
                    _currentCenter = point;
                  });
                  _mapController.move(point, _mapController.camera.zoom);
                  _scheduleReverseGeocode(point);
                },
                onPositionChanged: _onPositionChanged,
              ),
              children: [
                TileLayer(
                  key: ValueKey(_currentLayer),
                  urlTemplate: _getTileUrl(),
                  subdomains: const ['0', '1', '2', '3'],
                  userAgentPackageName: 'com.ngam.business',
                  tileBuilder: _currentLayer == MapLayerType.darkMatter
                      ? (context, tileWidget, tile) {
                          return ColorFiltered(
                            colorFilter: const ColorFilter.matrix([
                              // Calibrated 1:1 Google Maps Dark Mode Color Matrix
                               0.489, -1.062, -0.418, 0.0, 272.461,
                              -0.201, -0.165, -0.604, 0.0, 273.593,
                              -0.155, -0.872,  0.174, 0.0, 270.512,
                               0.0,    0.0,    0.0,   1.0,   0.0,
                            ]),
                            child: tileWidget,
                          );
                        }
                      : null,
                ),

                // Grab-style soft blue circular accuracy / selection halo around target
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: _currentCenter,
                      color: const Color(0xFF42A5F5).withValues(alpha: 0.12),
                      borderColor: const Color(0xFF42A5F5).withValues(alpha: 0.35),
                      borderStrokeWidth: 1.5,
                      radius: 85,
                      useRadiusInMeter: true,
                    ),
                  ],
                ),

                // User GPS blue dot if available (Grab Style)
                if (_userGpsLocation != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _userGpsLocation!,
                        width: 22,
                        height: 22,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF1E88E5),
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),

            // ── 2. Fixed Center Pin Overlay (Grab Style Teardrop & Pill)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 42.0), // Align pin tip with exact map center
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Grab-style "Drop-off point" / "Lokasi Kedai" Red Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE53935), // Grab red badge
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'map_picker.store_location'.tr(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),

                    // Crisp Solid Teardrop Pin (Grab / Google Maps Style)
                    AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(0, -(_pulseController.value * 4)),
                          child: child,
                        );
                      },
                      child: const SizedBox(
                        width: 30,
                        height: 40,
                        child: CustomPaint(
                          painter: _SolidMapPinPainter(
                            color: Color(0xFFE53935),
                          ),
                        ),
                      ),
                    ),

                    // Ground shadow underneath pin tip
                    Container(
                      width: 11,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── 3. Top Floating Navigation Bar (Grab Style) ──
            Positioned(
              top: topPadding + 12,
              left: 16,
              right: 16,
              child: Builder(
                builder: (context) {
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  final primaryText = NgamSurfaceTokens.textPrimary(isDark);
                  final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          // Back Button (Circular Glass Button)
                          _buildCircularWhiteBtn(
                            isDark: isDark,
                            icon: HugeIcons.strokeRoundedArrowLeft01,
                            iconColor: primaryText,
                            onTap: () {
                              if (Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              } else {
                                GlassNavButton.safeNavBack(
                                  context,
                                  fallbackRoute: '/business-profile',
                                );
                              }
                            },
                            tooltip: 'map_picker.back'.tr(),
                          ),
                          const SizedBox(width: 10),

                          // Search Bar Capsule (Ngam Maps Glassmorphism 44px)
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(26),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                                child: Container(
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF0C0C0C).withValues(alpha: 0.72)
                                        : Colors.white.withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(26),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.14)
                                          : Colors.black.withValues(alpha: 0.08),
                                      width: 1.0,
                                    ),
                                    boxShadow: isDark
                                        ? null
                                        : [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.08),
                                              blurRadius: 12,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                  ),
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 14),
                                      const HugeIcon(
                                        icon: HugeIcons.strokeRoundedSearch01,
                                        color: Color(0xFF42A5F5),
                                        size: 18,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: TextField(
                                          controller: _searchController,
                                          focusNode: _searchFocusNode,
                                          onChanged: _onSearchChanged,
                                          style: TextStyle(color: primaryText, fontSize: 13.5, fontWeight: FontWeight.w500),
                                          decoration: InputDecoration(
                                            hintText: 'map_picker.search_hint'.tr(),
                                            hintStyle: TextStyle(color: secondaryText, fontSize: 13.5),
                                            filled: false,
                                            fillColor: Colors.transparent,
                                            isDense: true,
                                            contentPadding: EdgeInsets.zero,
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                            errorBorder: InputBorder.none,
                                            disabledBorder: InputBorder.none,
                                            focusedErrorBorder: InputBorder.none,
                                          ),
                                        ),
                                      ),
                                      if (_isSearching)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 10),
                                          child: SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF42A5F5)),
                                          ),
                                        )
                                      else if (_searchController.text.isNotEmpty)
                                        IconButton(
                                          icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: secondaryText, size: 18),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() {
                                              _searchResults = [];
                                            });
                                          },
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Search Results Dropdown List
                      if (_searchResults.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          constraints: const BoxConstraints(maxHeight: 220),
                          decoration: BoxDecoration(
                            color: NgamSurfaceTokens.cardBg(isDark),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: NgamSurfaceTokens.border(isDark)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shrinkWrap: true,
                            itemCount: _searchResults.length,
                            separatorBuilder: (_, __) => Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
                            itemBuilder: (context, index) {
                              final item = _searchResults[index];
                              return ListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                leading: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF00B14F).withValues(alpha: 0.1),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const HugeIcon(icon: HugeIcons.strokeRoundedLocation01, color: Color(0xFF00B14F), size: 16),
                                ),
                                title: Text(
                                  item['title'] as String,
                                  style: TextStyle(color: primaryText, fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                                subtitle: (item['subtitle'] as String).isNotEmpty
                                    ? Text(
                                        item['subtitle'] as String,
                                        style: TextStyle(color: secondaryText, fontSize: 11),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : null,
                                onTap: () => _selectSearchResult(item),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),

            // ── 4. Map Action Controls (Floating Cleanly Above Bottom Sheet) ──
            Positioned(
              bottom: 202 + MediaQuery.of(context).padding.bottom,
              left: 16,
              right: 16,
              child: Builder(
                builder: (context) {
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // NgamMaps Attribution Badge (Bottom Left)
                      NgamMapsAttributionBadge(isDark: isDark),

                      // GPS / Crosshair Button (Bottom Right)
                      _buildCircularWhiteBtn(
                        isDark: isDark,
                        size: 44,
                        icon: HugeIcons.strokeRoundedGps01,
                        iconColor: NgamSurfaceTokens.textPrimary(isDark),
                        isLoading: _isLocating,
                        onTap: () => _locateMe(isAuto: false),
                        tooltip: 'map_picker.my_location'.tr(),
                      ),
                    ],
                  );
                },
              ),
            ),

            // ── 5. Ngam Glassmorphism Bottom Destination Sheet ──
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Builder(
                builder: (context) {
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  final primaryText = NgamSurfaceTokens.textPrimary(isDark);
                  final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
                  return ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0C0C0C).withValues(alpha: 0.78)
                              : Colors.white.withValues(alpha: 0.94),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.12),
                              blurRadius: 20,
                              offset: const Offset(0, -4),
                            ),
                          ],
                        ),
                        child: SafeArea(
                          top: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Drag Handle Pill
                              Container(
                                width: 44,
                                height: 4,
                                margin: const EdgeInsets.only(bottom: 14),
                                decoration: BoxDecoration(
                                  color: NgamSurfaceTokens.handleColor(isDark),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),

                              // Location Detail Card
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0C0C0C).withValues(alpha: 0.40)
                                      : NgamSurfaceTokens.subCardBg(false),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.20)
                                        : NgamSurfaceTokens.border(false),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF42A5F5).withValues(alpha: 0.16),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const HugeIcon(
                                        icon: HugeIcons.strokeRoundedLocation01,
                                        color: Color(0xFF42A5F5),
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  _currentAddressTitle,
                                                  style: TextStyle(
                                                    color: primaryText,
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: -0.2,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (_isReverseGeocoding) ...[
                                                const SizedBox(width: 6),
                                                const SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child: CircularProgressIndicator(strokeWidth: 1.8, color: Color(0xFF42A5F5)),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '0km • $_currentAddressSubtitle',
                                            style: TextStyle(
                                              color: secondaryText,
                                              fontSize: 12,
                                              height: 1.25,
                                            ),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Confirm Location CTA Button
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: () {
                                    if (Navigator.of(context).canPop()) {
                                      Navigator.pop(context, _currentCenter);
                                    } else {
                                      GlassNavButton.safeNavBack(context, fallbackRoute: '/business-profile');
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF42A5F5),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(25),
                                    ),
                                  ),
                                  child: Text(
                                    'map_picker.confirm_location'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

  Widget _buildCircularWhiteBtn({
    required bool isDark,
    required List<List<dynamic>> icon,
    required VoidCallback onTap,
    required String tooltip,
    Color? iconColor,
    double size = 44,
    bool isLoading = false,
  }) {
    final effectiveIconColor = iconColor ?? NgamSurfaceTokens.textPrimary(isDark);
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(size / 2),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0C0C0C).withValues(alpha: 0.72)
                      : Colors.white.withValues(alpha: 0.92),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.08),
                    width: 1.0,
                  ),
                ),
                child: Center(
                  child: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF42A5F5)),
                        )
                      : HugeIcon(icon: icon, color: effectiveIconColor, size: 20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp solid Grab / Google Maps style teardrop map pin (100% --wasm safe).
class _SolidMapPinPainter extends CustomPainter {
  final Color color;

  const _SolidMapPinPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final r = w * 0.40;
    final cy = r + 1.5;

    final path = Path()
      ..moveTo(cx, h - 1)
      ..cubicTo(
        cx - r * 0.72,
        cy + r * 1.15,
        cx - r,
        cy + r * 0.42,
        cx - r,
        cy,
      )
      ..arcToPoint(
        Offset(cx + r, cy),
        radius: Radius.circular(r),
        clockwise: true,
      )
      ..cubicTo(
        cx + r,
        cy + r * 0.42,
        cx + r * 0.72,
        cy + r * 1.15,
        cx,
        h - 1,
      )
      ..close();

    // Soft drop shadow
    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.40), 5.0, false);

    // Solid pin body
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Crisp thin white rim
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    canvas.drawPath(path, borderPaint);

    // Inner solid white circle
    final dotPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx, cy), r * 0.34, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _SolidMapPinPainter oldDelegate) =>
      oldDelegate.color != color;
}
