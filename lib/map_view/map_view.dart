import 'package:flutter/material.dart';
import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/api/model.dart';
import 'package:public_transport_assistant/route_search/model.dart';
import 'package:public_transport_assistant/route_search/route_searcher.dart';
import 'package:public_transport_assistant/map_view/map_widget.dart';
import 'package:public_transport_assistant/map_view/route_selector_card.dart';
import 'package:public_transport_assistant/map_view/stop_search_sheet.dart';

class _RouteStep {
  final Object tripId;
  final String routeName;
  final Color color;
  final String fromStopName;
  final String toStopName;
  final int departureTime;
  final int arrivalTime;
  final int stopCount;

  const _RouteStep({
    required this.tripId,
    required this.routeName,
    required this.color,
    required this.fromStopName,
    required this.toStopName,
    required this.departureTime,
    required this.arrivalTime,
    required this.stopCount,
  });
}

class MapView extends StatefulWidget {
  const MapView({super.key});

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const String _cityFilePath = 'city.bin';
  static const List<Color> _tripColors = [
    Color(0xFFD32F2F),
    Color(0xFF1565C0),
    Color(0xFF2E7D32),
    Color(0xFF6A1B9A),
    Color(0xFF00838F),
    Color(0xFFAD1457),
    Color(0xFF4E342E),
    Color(0xFF283593),
  ];

  late Future<CityData> _cityFuture;
  late TimeOfDay _departureTime;
  String? _originStop;
  String? _destinationStop;
  bool _hasUserModifiedOrigin = false;
  bool _isSearching = false;
  RouteSearchResult? _searchResult;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _cityFuture = CityData.fromFile(_cityFilePath);
    _departureTime = TimeOfDay.now();
  }

  List<String> _extractStops(CityData cityData) {
    final seen = <String>{};
    final groups = <String>[];

    for (final group in cityData.stopGroups.values) {
      final label = group.name;
      if (seen.add(label)) {
        groups.add(label);
      }
    }

    return groups;
  }

  StopGroup? _findStopGroupByName(CityData cityData, String name) {
    for (final group in cityData.stopGroups.values) {
      if (group.name == name) {
        return group;
      }
    }
    return null;
  }

  int _departureTimeInSeconds() {
    return _departureTime.hour * 3600 + _departureTime.minute * 60;
  }

  String _formatSecondsOfDay(int seconds) {
    final normalized = ((seconds % 86400) + 86400) % 86400;
    final hours = (normalized ~/ 3600).toString().padLeft(2, '0');
    final minutes = ((normalized % 3600) ~/ 60).toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  String _resolveRouteName(CityData cityData, TransitConnection leg) {
    final route = cityData.routes[leg.routeId];
    if (route != null && route.name.isNotEmpty) {
      return route.name;
    }
    return 'Route ${leg.routeId}';
  }

  void _clearSearchResult() {
    if (_searchResult != null || _searchError != null) {
      _searchResult = null;
      _searchError = null;
    }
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
        _clearSearchResult();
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
      _clearSearchResult();
    });
    _notifyRouteChange();
  }

  void _retryLoad() {
    setState(() {
      _cityFuture = CityData.fromFile(_cityFilePath);
      _hasUserModifiedOrigin = false;
      _clearSearchResult();
    });
  }

  void _swapStops() {
    setState(() {
      final temp = _originStop;
      _originStop = _destinationStop;
      _destinationStop = temp;
      _hasUserModifiedOrigin = true;
      _clearSearchResult();
    });
    _notifyRouteChange();
  }

  Future<void> _pickDepartureTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _departureTime,
    );

    if (picked != null && mounted) {
      setState(() {
        _departureTime = picked;
        _clearSearchResult();
      });
      _notifyRouteChange();
    }
  }

  void _resetDepartureTimeToNow() {
    setState(() {
      _departureTime = TimeOfDay.now();
      _clearSearchResult();
    });
    _notifyRouteChange();
  }

  Future<void> _searchRoute(CityData cityData) async {
    final originName = _originStop;
    final destinationName = _destinationStop;
    if (originName == null ||
        destinationName == null ||
        originName == destinationName) {
      return;
    }

    final originGroup = _findStopGroupByName(cityData, originName);
    final destinationGroup = _findStopGroupByName(cityData, destinationName);
    if (originGroup == null || destinationGroup == null) {
      setState(() {
        _searchResult = null;
        _searchError = 'Selected stop group was not found in city data.';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _searchError = null;
    });

    try {
      final searcher = RouteSearcher(
        cityData: cityData,
        maxSpeedMetersPerTimeUnit: 25.0,
        transferPenalty: 120.0,
      );

      final result = searcher.findEarliestRouteBetweenGroups(
        startGroupId: originGroup.id,
        goalGroupId: destinationGroup.id,
        startTime: _departureTimeInSeconds(),
      );

      if (!mounted) return;
      setState(() {
        _searchResult = result;
        _searchError = result.found
            ? null
            : 'No route found from $originName to $destinationName.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searchResult = null;
        _searchError = 'Route search failed: $error';
      });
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

  List<_RouteStep> _buildRouteSteps(
    CityData cityData,
    List<TransitConnection> legs,
  ) {
    if (legs.isEmpty) return const [];

    final colorByTrip = <Object, Color>{};
    for (final leg in legs) {
      colorByTrip.putIfAbsent(
        leg.tripId,
        () => _tripColors[colorByTrip.length % _tripColors.length],
      );
    }

    final steps = <_RouteStep>[];
    var currentTripId = legs.first.tripId;
    var firstLeg = legs.first;
    var lastLeg = legs.first;
    var legCount = 1;

    String stopLabel(String stopId) {
      return cityData.stops[stopId]?.name ?? stopId;
    }

    for (var i = 1; i < legs.length; i++) {
      final leg = legs[i];
      if (leg.tripId == currentTripId) {
        lastLeg = leg;
        legCount++;
      } else {
        steps.add(
          _RouteStep(
            tripId: currentTripId,
            routeName: _resolveRouteName(cityData, firstLeg),
            color: colorByTrip[currentTripId] ?? _tripColors.first,
            fromStopName: stopLabel(firstLeg.fromStopId),
            toStopName: stopLabel(lastLeg.toStopId),
            departureTime: firstLeg.departureTime,
            arrivalTime: lastLeg.arrivalTime,
            stopCount: legCount,
          ),
        );
        currentTripId = leg.tripId;
        firstLeg = leg;
        lastLeg = leg;
        legCount = 1;
      }
    }

    steps.add(
      _RouteStep(
        tripId: currentTripId,
        routeName: _resolveRouteName(cityData, firstLeg),
        color: colorByTrip[currentTripId] ?? _tripColors.first,
        fromStopName: stopLabel(firstLeg.fromStopId),
        toStopName: stopLabel(lastLeg.toStopId),
        departureTime: firstLeg.departureTime,
        arrivalTime: lastLeg.arrivalTime,
        stopCount: legCount,
      ),
    );

    return steps;
  }

  Widget _buildSearchBanner(CityData cityData) {
    if (_isSearching) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Searching earliest route...'),
            ],
          ),
        ),
      );
    }

    if (_searchError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.info_outline),
              const SizedBox(width: 10),
              Expanded(child: Text(_searchError!)),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _searchError = null),
              ),
            ],
          ),
        ),
      );
    }

    final result = _searchResult;
    if (result == null || !result.found || result.arrivalTime == null) {
      return const SizedBox.shrink();
    }

    final durationMinutes = result.totalDuration != null
        ? (result.totalDuration! / 60).round()
        : 0;
    final steps = _buildRouteSteps(cityData, result.legs);

    return Card(
      elevation: 4,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
              child: Row(
                children: [
                  const Icon(Icons.directions_transit),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Arrive at ${_formatSecondsOfDay(result.arrivalTime!)} '
                          '($durationMinutes min)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          '${steps.length} '
                          '${steps.length == 1 ? 'ride' : 'rides'} · '
                          '${result.legs.length} '
                          '${result.legs.length == 1 ? 'leg' : 'legs'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _searchResult = null),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: steps.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 42),
                itemBuilder: (context, index) {
                  final step = steps[index];
                  final isTransfer = index > 0;
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: step.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        if (isTransfer)
                          Text(
                            'XFER',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: step.color,
                            ),
                          ),
                      ],
                    ),
                    title: Text(
                      '${step.fromStopName} → ${step.toStopName}',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      '${_formatSecondsOfDay(step.departureTime)} – '
                      '${_formatSecondsOfDay(step.arrivalTime)} · '
                      '${step.routeName} (${step.stopCount} '
                      '${step.stopCount == 1 ? 'stop' : 'stops'})',
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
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

          final activeRouteLegs =
              (_searchResult != null && _searchResult!.found)
              ? _searchResult!.legs
              : const <TransitConnection>[];

          return SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: MapWidget(
                    cityData: cityData,
                    originStop: _originStop,
                    destinationStop: _destinationStop,
                    routeLegs: activeRouteLegs,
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
                            _clearSearchResult();
                          });
                          _notifyRouteChange();
                        },
                      ),
                      onDestinationTap: () => _pickStop(
                        title: 'Select destination stop',
                        availableStops: availableStops,
                        currentValue: _destinationStop,
                        onSelected: (value) {
                          setState(() {
                            _destinationStop = value;
                            _clearSearchResult();
                          });
                          _notifyRouteChange();
                        },
                      ),
                      onClearOrigin: _originStop != null
                          ? () {
                              setState(() {
                                _originStop = null;
                                _hasUserModifiedOrigin = true;
                                _clearSearchResult();
                              });
                              _notifyRouteChange();
                            }
                          : null,
                      onClearDestination: _destinationStop != null
                          ? () {
                              setState(() {
                                _destinationStop = null;
                                _clearSearchResult();
                              });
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
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _buildSearchBanner(cityData),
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
