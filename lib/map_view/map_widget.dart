import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geodesy/geodesy.dart' as geo;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/api/model.dart';
import 'package:public_transport_assistant/route_search/model.dart';

class MapWidget extends StatefulWidget {
  const MapWidget({
    super.key,
    required this.cityData,
    required this.routeSearchResult,
    this.originStop,
    this.destinationStop,
    this.onClosestStopDetected,
  });

  final CityData cityData;
  final String? originStop;
  final String? destinationStop;
  final RouteSearchResult? routeSearchResult;
  final ValueChanged<String>? onClosestStopDetected;

  bool isChangedRoute(RouteSearchResult? newRoute) {
    RouteSearchResult? oldRoute = routeSearchResult;

    if (oldRoute == null || newRoute == null) {
      return oldRoute != newRoute;
    }

    return oldRoute.equals(newRoute);
  }

  @override
  State<MapWidget> createState() => _MapWidgetState();
}

class _MapWidgetState extends State<MapWidget> {
  static const List<String> _tripPalette = [
    '#D32F2F', // Red
    '#1565C0', // Blue
    '#2E7D32', // Green
    '#6A1B9A', // Purple
    '#00838F', // Teal
    '#AD1457', // Magenta
    '#4E342E', // Brown
    '#283593', // Indigo
  ];

  MapLibreMapController? _mapController;

  bool _styleLoaded = false;
  bool _markersAdded = false;
  bool _selectedStopsLayerAdded = false;
  bool _routeLayerAdded = false;

  bool _isFollowingUser = true;

  LatLng _center = const LatLng(0, 0);

  @override
  void initState() {
    super.initState();
    _applyCityData(widget.cityData, resetLayers: false);
  }

  @override
  void didUpdateWidget(covariant MapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    final cityChanged = !identical(oldWidget.cityData, widget.cityData);
    final selectionChanged =
        oldWidget.originStop != widget.originStop ||
        oldWidget.destinationStop != widget.destinationStop;

    if (cityChanged) {
      _applyCityData(widget.cityData, resetLayers: true);
      return;
    }

    if (selectionChanged) {
      _updateSelectedStopsLayer();
    }

    if (oldWidget.isChangedRoute(widget.routeSearchResult)) {
      _updateRouteLayer();

      final newRoute = widget.routeSearchResult;
      if (newRoute != null && newRoute.isNotEmpty) {
        _fitCameraToRoute();
      }
    }
  }

  Map<String?, String> _buildTripColorMap() {
    final route = widget.routeSearchResult;
    if (route == null) {
      return {};
    }

    final map = <String?, String>{null: "#000000"};
    var colorIndex = 0;

    for (final leg in route.legs) {
      final tripId = leg.connection?.tripId;

      if (!map.containsKey(tripId)) {
        map[tripId] = _tripPalette[colorIndex % _tripPalette.length];
        colorIndex++;
      }
    }

    return map;
  }

  void _applyCityData(CityData cityData, {required bool resetLayers}) {
    final groups = cityData.stopGroups.values.toList();

    if (groups.isNotEmpty) {
      final latitudeMin = groups.map((g) => g.latitude).reduce(min);
      final latitudeMax = groups.map((g) => g.latitude).reduce(max);

      final longitudeMin = groups.map((g) => g.longitude).reduce(min);
      final longitudeMax = groups.map((g) => g.longitude).reduce(max);

      _center = LatLng(
        (latitudeMin + latitudeMax) / 2,
        (longitudeMin + longitudeMax) / 2,
      );
    }

    if (resetLayers) {
      _markersAdded = false;
      _selectedStopsLayerAdded = false;
      _routeLayerAdded = false;
    }

    _addMarkersIfReady();
  }

  void _onMapCreated(MapLibreMapController controller) {
    debugPrint('MAP CREATED');
    _mapController = controller;
    _addMarkersIfReady();
  }

  void _onStyleLoaded() {
    _styleLoaded = true;
    _markersAdded = false;
    _selectedStopsLayerAdded = false;
    _routeLayerAdded = false;
    _addMarkersIfReady();
  }

  Future<void> _addMarkersIfReady() async {
    final controller = _mapController;
    final cityData = widget.cityData;

    if (controller == null ||
        !_styleLoaded ||
        cityData.stops.isEmpty ||
        _markersAdded) {
      return;
    }

    _markersAdded = true;

    try {
      final geoJson = {
        'type': 'FeatureCollection',
        'features': cityData.stops.entries.map((stop) {
          return {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [stop.value.longitude, stop.value.latitude],
            },
            'properties': {'id': stop.key, 'name': stop.value.name},
          };
        }).toList(),
      };

      await controller.addSource(
        'stop-groups-source',
        GeojsonSourceProperties(data: geoJson),
      );

      await controller.addCircleLayer(
        'stop-groups-source',
        'stop-groups-layer',
        const CircleLayerProperties(
          circleRadius: 4,
          circleColor: '#1976D2',
          circleOpacity: 0.85,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 1,
        ),
      );

      await _updateRouteLayer();
      await _updateSelectedStopsLayer();

      final route = widget.routeSearchResult;
      if (route != null && route.isNotEmpty) {
        await _fitCameraToRoute();
      }
    } catch (e, st) {
      debugPrint('Failed to render stop groups: $e\n$st');
      _markersAdded = false;
    }
  }

  Map<String, Object> _buildRouteLineGeoJson() {
    final route = widget.routeSearchResult;
    if (route == null) {
      return {};
    }

    final features = [];
    final colorMap = _buildTripColorMap();

    for (var i = 0; i < route.routeLength; i++) {
      final leg = route.legs[i];
      final fromStop = widget.cityData.stops[leg.fromStopId];
      final toStop = widget.cityData.stops[leg.toStopId];

      if (fromStop == null || toStop == null) continue;

      final isTransfer = i > 0 && route.legs[i - 1] != leg;
      final hexColor = colorMap[leg.connection?.tripId] ?? '#D32F2F';

      features.add({
        'type': 'Feature',
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [fromStop.longitude, fromStop.latitude],
            [toStop.longitude, toStop.latitude],
          ],
        },
        'properties': {
          'legIndex': i,
          'tripId': leg.connection?.tripId,
          'isTransfer': isTransfer,
          'color': hexColor,
        },
      });
    }

    return {'type': 'FeatureCollection', 'features': features};
  }

  Map<String, Object> _buildRouteStopsGeoJson() {
    final route = widget.routeSearchResult;
    if (route == null) {
      return {};
    }

    final features = [];
    final seenStopIds = <String>{};
    final colorMap = _buildTripColorMap();

    for (var i = 0; i < route.routeLength; i++) {
      final leg = route.legs[i];
      final isTransferAtStart = i > 0 && route.legs[i - 1] != leg;
      final hexColor = colorMap[leg.connection?.tripId] ?? '#D32F2F';

      final fromStop = widget.cityData.stops[leg.fromStopId];
      if (fromStop != null && seenStopIds.add(fromStop.id)) {
        features.add({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [fromStop.longitude, fromStop.latitude],
          },
          'properties': {
            'id': fromStop.id,
            'name': fromStop.name,
            'tripId': leg.connection?.tripId,
            'isTransfer': isTransferAtStart,
            'color': hexColor,
          },
        });
      }

      final toStop = widget.cityData.stops[leg.toStopId];
      if (toStop != null && seenStopIds.add(toStop.id)) {
        features.add({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [toStop.longitude, toStop.latitude],
          },
          'properties': {
            'id': toStop.id,
            'name': toStop.name,
            'tripId': leg.connection?.tripId,
            'isTransfer': false,
            'color': hexColor,
          },
        });
      }
    }

    return {'type': 'FeatureCollection', 'features': features};
  }

  Future<void> _updateRouteLayer() async {
    final controller = _mapController;
    if (controller == null || !_styleLoaded || !_markersAdded) {
      return;
    }

    final lineGeoJson = _buildRouteLineGeoJson();
    final stopsGeoJson = _buildRouteStopsGeoJson();

    try {
      if (_routeLayerAdded) {
        await controller.setGeoJsonSource('route-line-source', lineGeoJson);
        await controller.setGeoJsonSource('route-stops-source', stopsGeoJson);
        return;
      }

      await controller.addSource(
        'route-line-source',
        GeojsonSourceProperties(data: lineGeoJson),
      );
      await controller.addLineLayer(
        'route-line-source',
        'route-line-layer',
        const LineLayerProperties(
          lineColor: ['get', 'color'],
          lineWidth: 5.5,
          lineOpacity: 0.92,
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );

      await controller.addSource(
        'route-stops-source',
        GeojsonSourceProperties(data: stopsGeoJson),
      );
      await controller.addCircleLayer(
        'route-stops-source',
        'route-stops-layer',
        const CircleLayerProperties(
          circleRadius: 6,
          circleColor: '#FFFFFF',
          circleOpacity: 1.0,
          circleStrokeColor: ['get', 'color'],
          circleStrokeWidth: 2.5,
        ),
      );

      _routeLayerAdded = true;
    } catch (e, st) {
      debugPrint('Failed to update route layer: $e\n$st');
    }
  }

  Future<void> _fitCameraToRoute() async {
    final route = widget.routeSearchResult;
    if (route == null) {
      return;
    }

    final controller = _mapController;
    if (controller == null || !_styleLoaded || route.isEmpty) {
      return;
    }

    final points = <LatLng>[];
    for (final leg in route.legs) {
      final fromStop = widget.cityData.stops[leg.fromStopId];
      final toStop = widget.cityData.stops[leg.toStopId];
      if (fromStop != null) {
        points.add(LatLng(fromStop.latitude, fromStop.longitude));
      }
      if (toStop != null) {
        points.add(LatLng(toStop.latitude, toStop.longitude));
      }
    }

    if (points.isEmpty) return;

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;

    for (final pt in points.skip(1)) {
      if (pt.latitude < minLat) minLat = pt.latitude;
      if (pt.latitude > maxLat) maxLat = pt.latitude;
      if (pt.longitude < minLng) minLng = pt.longitude;
      if (pt.longitude > maxLng) maxLng = pt.longitude;
    }

    try {
      if (_isFollowingUser) {
        await controller.updateMyLocationTrackingMode(
          MyLocationTrackingMode.none,
        );
        if (mounted) {
          setState(() => _isFollowingUser = false);
        }
      }

      final bounds = LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      );

      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          bounds,
          top: 190,
          bottom: 260,
          left: 48,
          right: 48,
        ),
      );
    } catch (e) {
      debugPrint('Failed to fit camera to route: $e');
    }
  }

  bool _matchesSelection(Stop stop, String? selectedValue) {
    if (selectedValue == null) return false;
    return stop.name == selectedValue || stop.id == selectedValue;
  }

  Map<String, Object> _buildSelectedStopsGeoJson() {
    final features = [];

    for (final stop in widget.cityData.stops.values) {
      final isOrigin = _matchesSelection(stop, widget.originStop);
      final isDestination = _matchesSelection(stop, widget.destinationStop);

      if (!isOrigin && !isDestination) continue;

      final role = isOrigin ? 'origin' : 'destination';
      features.add({
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [stop.longitude, stop.latitude],
        },
        'properties': {'id': stop.id, 'name': stop.name, 'role': role},
      });
    }

    return {'type': 'FeatureCollection', 'features': features};
  }

  Future<void> _updateSelectedStopsLayer() async {
    final controller = _mapController;
    if (controller == null || !_styleLoaded || !_markersAdded) {
      return;
    }

    final geoJson = _buildSelectedStopsGeoJson();

    try {
      if (_selectedStopsLayerAdded) {
        await controller.setGeoJsonSource('selected-stops-source', geoJson);
        return;
      }

      await controller.addSource(
        'selected-stops-source',
        GeojsonSourceProperties(data: geoJson),
      );

      // Green (#2E7D32) for origin, orange (#EF6C00) for destination.
      await controller.addCircleLayer(
        'selected-stops-source',
        'selected-stops-layer',
        const CircleLayerProperties(
          circleRadius: 8,
          circleColor: [
            'match',
            ['get', 'role'],
            'origin',
            '#2E7D32',
            'destination',
            '#EF6C00',
            '#2E7D32',
          ],
          circleOpacity: 1.0,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ),
      );

      _selectedStopsLayerAdded = true;
    } catch (e) {
      debugPrint('Failed to update selected stops layer: $e');
    }
  }

  void _onUserLocationUpdated(UserLocation userLocation) {
    final onClosestStopDetected = widget.onClosestStopDetected;
    if (onClosestStopDetected == null) return;

    final position = userLocation.position;
    final userLatLng = geo.LatLng(position.latitude, position.longitude);

    Stop? closestStop;
    double minDistance = double.infinity;

    for (final stop in widget.cityData.stops.values) {
      final distance = geo.Haversine().distance(
        userLatLng,
        geo.LatLng(stop.latitude, stop.longitude),
      );

      if (distance < minDistance) {
        minDistance = distance;
        closestStop = stop;
      }
    }

    if (closestStop != null) {
      onClosestStopDetected(closestStop.name);
    }
  }

  void _onCameraTrackingDismissed() {
    if (!mounted || !_isFollowingUser) return;

    setState(() {
      _isFollowingUser = false;
    });
  }

  void _onCameraTrackingChanged(MyLocationTrackingMode mode) {
    final isFollowing = mode != MyLocationTrackingMode.none;

    if (!mounted || _isFollowingUser == isFollowing) return;

    setState(() {
      _isFollowingUser = isFollowing;
    });
  }

  Future<void> _resumeLocationFollowing() async {
    final controller = _mapController;
    if (controller == null) return;

    try {
      await controller.updateMyLocationTrackingMode(
        MyLocationTrackingMode.trackingCompass,
      );

      if (!mounted) return;

      setState(() {
        _isFollowingUser = true;
      });
    } catch (e) {
      debugPrint('Failed to resume location tracking: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        MapLibreMap(
          styleString: 'https://tiles.openfreemap.org/styles/liberty',

          // Fallback position while waiting for GPS.
          initialCameraPosition: CameraPosition(target: _center, zoom: 12),

          onMapCreated: _onMapCreated,
          onStyleLoadedCallback: _onStyleLoaded,

          compassEnabled: true,
          compassViewPosition: CompassViewPosition.topRight,
          // Increase `y` to push the compass further down from the top edge.
          compassViewMargins: const Point<num>(16, 216),

          myLocationEnabled: true,
          myLocationTrackingMode: MyLocationTrackingMode.trackingCompass,
          myLocationRenderMode: MyLocationRenderMode.compass,

          onUserLocationUpdated: _onUserLocationUpdated,

          onCameraTrackingDismissed: _onCameraTrackingDismissed,
          onCameraTrackingChanged: _onCameraTrackingChanged,

          locationEnginePlatforms: const LocationEnginePlatforms.android(
            enableHighAccuracy: true,
          ),
        ),

        if (!_isFollowingUser)
          Positioned(
            right: 16,
            bottom: 32,
            child: FloatingActionButton(
              heroTag: 'follow-location-button',
              onPressed: _resumeLocationFollowing,
              tooltip: 'Follow my location',
              backgroundColor: Colors.white,
              foregroundColor: Theme.of(context).colorScheme.primary,
              child: const Icon(Icons.my_location),
            ),
          ),
      ],
    );
  }
}
