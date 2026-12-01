import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geodesy/geodesy.dart' as geo;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/api/model.dart';

class MapWidget extends StatefulWidget {
  const MapWidget({
    super.key,
    required this.cityData,
    this.originStop,
    this.destinationStop,
    this.onClosestStopDetected,
  });

  final CityData cityData;
  final String? originStop;
  final String? destinationStop;
  final ValueChanged<String>? onClosestStopDetected;

  @override
  State<MapWidget> createState() => _MapWidgetState();
}

class _MapWidgetState extends State<MapWidget> {
  MapLibreMapController? _mapController;

  bool _styleLoaded = false;
  bool _markersAdded = false;
  bool _selectedStopsLayerAdded = false;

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
    } else if (selectionChanged) {
      _updateSelectedStopsLayer();
    }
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

      await _updateSelectedStopsLayer();

      // IMPORTANT:
      // Do not animate the camera here.
      // Location tracking controls the camera automatically.
    } catch (e) {
      debugPrint('Failed to render stop groups: $e');
      _markersAdded = false;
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

  // Called when MapLibre stops following the user's location,
  // for example, when the user manually moves the map.
  void _onCameraTrackingDismissed() {
    if (!mounted || !_isFollowingUser) return;

    setState(() {
      _isFollowingUser = false;
    });
  }

  // Keep our UI state synchronized with MapLibre.
  void _onCameraTrackingChanged(MyLocationTrackingMode mode) {
    final isFollowing = mode != MyLocationTrackingMode.none;

    if (!mounted || _isFollowingUser == isFollowing) return;

    setState(() {
      _isFollowingUser = isFollowing;
    });
  }

  // Resume location following when the user presses the button.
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

        // Return-to-location button.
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
