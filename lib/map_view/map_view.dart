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

  late Future<CityData> _cityFuture;
  late TimeOfDay _departureTime;
  String? _originStop;
  String? _destinationStop;
  bool _hasUserModifiedOrigin = false;
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    _cityFuture = CityData.fromFile(_cityFilePath);
    _departureTime = TimeOfDay.now();
  }

  List<String> _extractStops(CityData cityData) {
    final seen = <String>{};
    final stops = <String>[];

    for (final group in cityData.stopGroups.values) {
      for (final stop in group.stops) {
        final label = stop.name;
        if (seen.add(label)) {
          stops.add(label);
        }
      }
    }

    return stops;
  }

  void _syncSelectionWithStops(List<String> availableStops) {
    final validSet = availableStops.toSet();
    final originValid = _originStop == null || validSet.contains(_originStop);
    final destinationValid =
        _destinationStop == null || validSet.contains(_destinationStop);

    if (originValid && destinationValid) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (!originValid) {
          _originStop = null;
          _hasUserModifiedOrigin = false;
        }
        if (!destinationValid) {
          _destinationStop = null;
        }
      });
      _notifyRouteChange();
    });
  }

  void _handleClosestStopDetected(String stopLabel) {
    if (!mounted || _hasUserModifiedOrigin || _originStop == stopLabel) {
      return;
    }

    setState(() {
      _originStop = stopLabel;
    });
    _notifyRouteChange();
  }

  void _retryLoad() {
    setState(() {
      _cityFuture = CityData.fromFile(_cityFilePath);
      _hasUserModifiedOrigin = false;
    });
  }

  void _swapStops() {
    setState(() {
      final temp = _originStop;
      _originStop = _destinationStop;
      _destinationStop = temp;
      _hasUserModifiedOrigin = true;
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
    required List<String> availableStops,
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
        stops: availableStops,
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
          final availableStops = _extractStops(cityData);
          _syncSelectionWithStops(availableStops);

          return SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: MapWidget(
                    cityData: cityData,
                    originStop: _originStop,
                    destinationStop: _destinationStop,
                    onClosestStopDetected: _handleClosestStopDetected,
                  ),
                ),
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
                        availableStops: availableStops,
                        currentValue: _originStop,
                        onSelected: (value) {
                          setState(() {
                            _originStop = value;
                            _hasUserModifiedOrigin = true;
                          });
                          _notifyRouteChange();
                        },
                      ),
                      onDestinationTap: () => _pickStop(
                        title: 'Select destination stop',
                        availableStops: availableStops,
                        currentValue: _destinationStop,
                        onSelected: (value) {
                          setState(() => _destinationStop = value);
                          _notifyRouteChange();
                        },
                      ),
                      onClearOrigin: _originStop != null
                          ? () {
                              setState(() {
                                _originStop = null;
                                _hasUserModifiedOrigin = true;
                              });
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
