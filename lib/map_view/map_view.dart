import 'package:flutter/material.dart';
import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/map_view/map_widget.dart';
import 'package:public_transport_assistant/map_view/route_selector_card.dart';
import 'package:public_transport_assistant/map_view/stop_search_sheet.dart';

class MapView extends StatefulWidget {
  const MapView({super.key});

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const String _cityFilePath = 'city.bin';
  static const List<String> _stops = [
    'Central Station',
    'City Hall',
    'University',
    'North Park',
    'Harbor Terminal',
    'Airport',
  ];

  late Future<CityData> _cityFuture;
  late TimeOfDay _departureTime;
  String? _originStop;
  String? _destinationStop;
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    _cityFuture = CityData.fromFile(_cityFilePath);
    _departureTime = TimeOfDay.now();
  }

  void _retryLoad() {
    setState(() {
      _cityFuture = CityData.fromFile(_cityFilePath);
    });
  }

  void _swapStops() {
    setState(() {
      final temp = _originStop;
      _originStop = _destinationStop;
      _destinationStop = temp;
    });
    _notifyRouteChange();
  }

  Future<void> _pickDepartureTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _departureTime,
    );

    if (picked != null && mounted) {
      setState(() => _departureTime = picked);
      _notifyRouteChange();
    }
  }

  void _resetDepartureTimeToNow() {
    setState(() => _departureTime = TimeOfDay.now());
    _notifyRouteChange();
  }

  Future<void> _searchRoute(CityData cityData) async {
    final origin = _originStop;
    final destination = _destinationStop;
    if (origin == null || destination == null || origin == destination) {
      return;
    }

    setState(() => _isSearching = true);

    try {
      // Replace this with your routing call using `cityData`, `origin`,
      // `destination`, and `_departureTime`.
      debugPrint(
        'Searching route in ${cityData.runtimeType}: '
        '$origin -> $destination at ${_formattedDepartureTime()}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  String _formattedDepartureTime() {
    final hour = _departureTime.hour.toString().padLeft(2, '0');
    final minute = _departureTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  void _notifyRouteChange() {
    debugPrint(
      'Selected route: $_originStop -> $_destinationStop at '
      '${_formattedDepartureTime()}',
    );
  }

  Future<void> _pickStop({
    required String title,
    required String? currentValue,
    required ValueChanged<String?> onSelected,
  }) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => StopSearchSheet(
        title: title,
        stops: _stops,
        selectedStop: currentValue,
      ),
    );

    if (result != null && mounted) {
      onSelected(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<CityData>(
        future: _cityFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 40),
                  const SizedBox(height: 12),
                  const Text('Failed to load city data'),
                  const SizedBox(height: 8),
                  Text('${snapshot.error}'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _retryLoad,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(child: Text('No city data available'));
          }

          final cityData = snapshot.data!;

          return SafeArea(
            child: Stack(
              children: [
                Positioned.fill(child: MapWidget(cityData: cityData)),
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: RouteSelectorCard(
                      origin: _originStop,
                      destination: _destinationStop,
                      departureTimeLabel: _departureTime.format(context),
                      onTimeTap: _pickDepartureTime,
                      onResetTime: _resetDepartureTimeToNow,
                      onOriginTap: () => _pickStop(
                        title: 'Select origin stop',
                        currentValue: _originStop,
                        onSelected: (value) {
                          setState(() => _originStop = value);
                          _notifyRouteChange();
                        },
                      ),
                      onDestinationTap: () => _pickStop(
                        title: 'Select destination stop',
                        currentValue: _destinationStop,
                        onSelected: (value) {
                          setState(() => _destinationStop = value);
                          _notifyRouteChange();
                        },
                      ),
                      onClearOrigin: _originStop != null
                          ? () {
                              setState(() => _originStop = null);
                              _notifyRouteChange();
                            }
                          : null,
                      onClearDestination: _destinationStop != null
                          ? () {
                              setState(() => _destinationStop = null);
                              _notifyRouteChange();
                            }
                          : null,
                      onSwap: (_originStop != null || _destinationStop != null)
                          ? _swapStops
                          : null,
                      onSearch: () => _searchRoute(cityData),
                      isSearching: _isSearching,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
