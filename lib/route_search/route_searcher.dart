import 'dart:collection';
import 'dart:math' as math;

import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/api/model.dart';
import 'package:public_transport_assistant/route_search/min_heap.dart';
import 'package:public_transport_assistant/route_search/model.dart';

class RouteSearcher {
  final CityData cityData;

  /// Maximum transit speed in meters per 1 unit of `arrivalTime`/`departureTime`.
  /// Adjust to match your timestamp units (e.g., ~25.0 m/s if time is in seconds).
  final double maxSpeedMetersPerTimeUnit;

  /// Optional tie-breaker penalty added when switching from one `tripId` to another.
  final double transferPenalty;

  const RouteSearcher({
    required this.cityData,
    this.maxSpeedMetersPerTimeUnit = 25.0,
    this.transferPenalty = 0.0,
  });

  RouteSearchResult findEarliestRouteBetweenGroups({
    required int startGroupId,
    required int goalGroupId,
    required int startTime,
  }) {
    final startGroup = cityData.stopGroups[startGroupId];
    final goalGroup = cityData.stopGroups[goalGroupId];
    if (startGroup == null ||
        goalGroup == null ||
        startGroup.stops.isEmpty ||
        goalGroup.stops.isEmpty) {
      return RouteSearchResult(found: false, startTime: startTime);
    }

    if (startGroupId == goalGroupId) {
      return RouteSearchResult(
        found: true,
        startTime: startTime,
        arrivalTime: startTime,
        legs: const [],
      );
    }

    final openSet = MinHeap<SearchNode>();
    final bestArrivalAtStop = <String, int>{};
    final closedStops = HashSet<String>();

    for (final stop in startGroup.stops) {
      bestArrivalAtStop[stop.id] = startTime;
      openSet.push(
        SearchNode(
          stopId: stop.id,
          arrivalTime: startTime,
          gScore: 0.0,
          fScore: _heuristicToGroup(stop.id, goalGroup),
        ),
      );
    }

    while (!openSet.isEmpty) {
      final current = openSet.pop();

      final groupsForStop = cityData.groupIdsByStopId[current.stopId];
      if (groupsForStop != null && groupsForStop.contains(goalGroupId)) {
        return RouteSearchResult(
          found: true,
          startTime: startTime,
          arrivalTime: current.arrivalTime,
          legs: _reconstructLegs(current),
        );
      }

      if (!closedStops.add(current.stopId)) {
        continue;
      }

      final outgoing = cityData.connectionsFromStop[current.stopId];
      if (outgoing == null || outgoing.isEmpty) {
        continue;
      }

      final startIdx = _firstConnectionIndex(outgoing, current.arrivalTime);
      for (var i = startIdx; i < outgoing.length; i++) {
        final conn = outgoing[i];
        if (conn.arrivalTime < conn.departureTime) {
          continue;
        }

        final previousBestArrival = bestArrivalAtStop[conn.toStopId];
        if (previousBestArrival != null &&
            conn.arrivalTime >= previousBestArrival) {
          continue;
        }

        bestArrivalAtStop[conn.toStopId] = conn.arrivalTime;

        final isTransfer =
            current.incomingConnection != null &&
            current.incomingConnection!.tripId != conn.tripId;
        final extraPenalty = isTransfer ? transferPenalty : 0.0;

        final elapsedFromStart = (conn.arrivalTime - startTime).toDouble();
        final newG = elapsedFromStart + extraPenalty;
        final newF = newG + _heuristicToGroup(conn.toStopId, goalGroup);

        openSet.push(
          SearchNode(
            stopId: conn.toStopId,
            arrivalTime: conn.arrivalTime,
            gScore: newG,
            fScore: newF,
            parent: current,
            incomingConnection: conn,
          ),
        );
      }
    }

    return RouteSearchResult(found: false, startTime: startTime);
  }

  double _heuristicToGroup(String currentStopId, StopGroup goalGroup) {
    final currentStop = cityData.stops[currentStopId];
    if (currentStop == null || maxSpeedMetersPerTimeUnit <= 0) {
      return 0.0;
    }

    final distanceMeters = _haversineMeters(
      currentStop.latitude,
      currentStop.longitude,
      goalGroup.latitude,
      goalGroup.longitude,
    );
    return distanceMeters / maxSpeedMetersPerTimeUnit;
  }

  static double _haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusMeters = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final radLat1 = _degToRad(lat1);
    final radLat2 = _degToRad(lat2);

    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(radLat1) *
            math.cos(radLat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  /// Returns the index of the first connection with `departureTime >= minDepartureTime`.
  int _firstConnectionIndex(
    List<TransitConnection> sortedConnections,
    int minDepartureTime,
  ) {
    var low = 0;
    var high = sortedConnections.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (sortedConnections[mid].departureTime < minDepartureTime) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  List<TransitConnection> _reconstructLegs(SearchNode goalNode) {
    final reversedLegs = <TransitConnection>[];
    SearchNode? cursor = goalNode;
    while (cursor?.incomingConnection != null) {
      reversedLegs.add(cursor!.incomingConnection!);
      cursor = cursor.parent;
    }
    return reversedLegs.reversed.toList(growable: false);
  }
}
