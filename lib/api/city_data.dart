import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:public_transport_assistant/api/generated/city_city_generated.dart'
    as city_fb;
import 'package:public_transport_assistant/api/model.dart';

class CityData {
  // ignore: unused_field
  final city_fb.City _city;

  late final UnmodifiableMapView<int, StopGroup> stopGroups;
  late final UnmodifiableMapView<String, Stop> stops;
  late final UnmodifiableMapView<int, Route> routes;
  late final UnmodifiableMapView<String, Trip> trips;

  /// Outgoing connections from each `stopId`, sorted ascending by `departureTime`.
  late final UnmodifiableMapView<String, List<TransitConnection>>
  connectionsFromStop;

  /// StopGroup IDs containing each `stopId` for transfer lookup.
  late final UnmodifiableMapView<String, List<int>> groupIdsByStopId;

  CityData(city_fb.City city) : _city = city {
    final groups = _getStopsAndGroups(city);
    stopGroups = UnmodifiableMapView(groups);

    final stopMap = <String, Stop>{};
    final stopToGroups = <String, List<int>>{};

    for (final group in groups.values) {
      for (final stop in group.stops) {
        stopMap[stop.id] = stop;
        stopToGroups.putIfAbsent(stop.id, () => []).add(group.id);
      }
    }

    stops = UnmodifiableMapView(stopMap);
    groupIdsByStopId = UnmodifiableMapView(stopToGroups);

    final parsedRoutes = _getRoutes(city);
    routes = UnmodifiableMapView(parsedRoutes);

    final tripMap = <String, Trip>{};
    final outgoing = <String, List<TransitConnection>>{};

    for (final route in parsedRoutes.values) {
      for (final trip in route.trips) {
        tripMap[trip.id] = trip;

        for (var i = 0; i + 1 < trip.stops.length; i++) {
          final current = trip.stops[i];
          final next = trip.stops[i + 1];

          outgoing
              .putIfAbsent(current.stopId, () => [])
              .add(
                TransitConnection(
                  routeId: route.id,
                  tripId: trip.id,
                  fromStopId: current.stopId,
                  toStopId: next.stopId,
                  departureTime: current.departureTime,
                  arrivalTime: next.arrivalTime,
                ),
              );
        }
      }
    }

    for (final list in outgoing.values) {
      list.sort((a, b) => a.departureTime.compareTo(b.departureTime));
    }

    trips = UnmodifiableMapView(tripMap);
    connectionsFromStop = UnmodifiableMapView(outgoing);
  }

  static Future<CityData> fromFile(String path) async {
    final data = await rootBundle.load(path);

    final bytes = Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );

    return CityData(city_fb.City(bytes));
  }

  static Map<int, StopGroup> _getStopsAndGroups(city_fb.City city) {
    final stopGroups = city.stopGroups;
    if (stopGroups == null) {
      throw FormatException("Invalid stop groups");
    }

    final result = <int, StopGroup>{};
    final nameToId = <String, int>{};

    for (var i = 0; i < stopGroups.length; i++) {
      final fbGroup = stopGroups[i];
      final stops = fbGroup.stops;

      if (stops == null) {
        throw FormatException("Invalid stops for group ${fbGroup.name}");
      }

      final id = i + 1;
      final stopGroup = StopGroup.fromFbs(
        fbGroup,
        id,
        stops.map(Stop.fromFbs).toList(),
      );

      result[id] = stopGroup;
      if (stopGroup.name.isNotEmpty) {
        nameToId[stopGroup.name] = id;
      }
    }

    for (var i = 0; i < stopGroups.length; i++) {
      final fbGroup = stopGroups[i];
      final neighbors = fbGroup.neighbors;
      if (neighbors == null || neighbors.isEmpty) continue;

      final id = i + 1;
      final resolvedNeighbors = <int, int>{};

      for (final neighbor in neighbors) {
        final neighborName = neighbor.stopGroupName;
        if (neighborName == null) continue;

        final neighborId = nameToId[neighborName];
        if (neighborId != null) {
          resolvedNeighbors[neighborId] = neighbor.distance;
        }
      }

      result[id] = result[id]!.copyWith(
        neighborDistances: Map.unmodifiable(resolvedNeighbors),
      );
    }

    return result;
  }

  static Map<int, Route> _getRoutes(city_fb.City city) {
    final routes = city.routes;
    if (routes == null) {
      throw FormatException("Invalid routes");
    }

    final result = <int, Route>{};

    for (var i = 0; i < routes.length; i++) {
      final route = Route.fromFbs(routes[i], i + 1);
      result[route.id] = route;
    }

    return result;
  }
}
