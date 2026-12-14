import 'dart:math' as math;

import 'package:public_transport_assistant/api/city_data.dart';
import 'package:public_transport_assistant/api/model.dart';
import 'package:public_transport_assistant/route_search/min_heap.dart';
import 'package:public_transport_assistant/route_search/model.dart';

class RouteSearcher {
  final CityData cityData;

  // Maximum transit speed in meters per 1 unit of `arrivalTime`/`departureTime`.
  // Adjust to match your timestamp units (e.g., ~25.0 m/s if time is in seconds).
  final double maxSpeedMetersPerTimeUnit;

  // Walking speed in meters per minute when moving to neighboring stop groups.
  final double walkSpeedMetersPerMinute;

  // Maximum walking distance in meters between neighboring stop groups.
  final int maxWalkDistanceMeters;

  // Number of real-world seconds represented by 1 timestamp unit.
  // Defaults to `1.0` (timestamps in seconds). Set to `60.0` if timestamps are
  // in minutes, or `0.001` if in milliseconds.
  final double timeUnitSeconds;

  // Penalty added when switching from one `tripId` to another, in the same units
  // as `arrivalTime`/`departureTime` (e.g., 180.0 = 3 minutes if time is in seconds).
  final double transferPenalty;

  // Minimum time required to transfer between different stops within the same
  // `StopGroup` (e.g., walking across platforms), in the same units as timestamps.
  final int intraGroupTransferTime;

  // Minimum time required to transfer between different trips at the exact same stop.
  final int sameStopTransferTime;

  // Maximum allowed total route duration (`arrivalTime - startTime`), in the same
  // units as timestamps. Defaults to 4 hours in seconds (`4 * 3600 = 14400`).
  final int maxRouteDuration;

  const RouteSearcher({
    required this.cityData,
    this.maxSpeedMetersPerTimeUnit = 25.0,
    this.walkSpeedMetersPerMinute = 100.0,
    this.maxWalkDistanceMeters = 300,
    this.timeUnitSeconds = 1.0,
    this.transferPenalty = 180.0,
    this.intraGroupTransferTime = 60,
    this.sameStopTransferTime = 0,
    this.maxRouteDuration = 14400,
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
        goalGroup.stops.isEmpty ||
        maxRouteDuration < 0) {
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

    final maxAllowedArrivalTime = startTime + maxRouteDuration;
    final openSet = MinHeap<SearchNode>();

    // Key format: "$stopId|${tripId ?? ''}"
    final settledBestG = <String, double>{};
    final settledBestArrival = <String, int>{};

    // Track earliest time we've already expanded a StopGroup so we don't
    // repeatedly fan out across large hubs for later arrivals.
    final bestGroupExpansionTime = <int, int>{};

    for (final stop in startGroup.stops) {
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

      if (current.arrivalTime > maxAllowedArrivalTime) {
        continue;
      }

      final groupsForStop = cityData.groupIdsByStopId[current.stopId];

      // 1. Already at a stop belonging to the goal group.
      if (groupsForStop != null && groupsForStop.contains(goalGroupId)) {
        return RouteSearchResult(
          found: true,
          startTime: startTime,
          arrivalTime: current.arrivalTime,
          legs: _reconstructLegs(current),
        );
      }

      // 2. Can walk from a stop group containing `current.stopId` directly to
      // a neighboring stop in `goalGroup` within `maxWalkDistanceMeters`.
      if (groupsForStop != null && maxWalkDistanceMeters >= 0) {
        final finalWalkLeg = _findFinalWalkLeg(
          currentNode: current,
          groupsForStop: groupsForStop,
          goalGroup: goalGroup,
          maxAllowedArrivalTime: maxAllowedArrivalTime,
        );
        if (finalWalkLeg != null) {
          final legs = _reconstructLegs(current)..add(finalWalkLeg);
          return RouteSearchResult(
            found: true,
            startTime: startTime,
            arrivalTime: finalWalkLeg.arrivalTime,
            legs: legs,
          );
        }
      }

      final currentTripId = current.incomingConnection?.tripId;
      final stateKey = '${current.stopId}|${currentTripId ?? ''}';

      final prevG = settledBestG[stateKey];
      final prevArr = settledBestArrival[stateKey];
      if (prevG != null &&
          prevArr != null &&
          current.gScore >= prevG &&
          current.arrivalTime >= prevArr) {
        continue;
      }
      if (prevG == null || current.gScore < prevG) {
        settledBestG[stateKey] = current.gScore;
      }
      if (prevArr == null || current.arrivalTime < prevArr) {
        settledBestArrival[stateKey] = current.arrivalTime;
      }

      // Compute transfers once for `current` rather than per outgoing edge.
      final currentTransfers = _countTransfers(current);

      // Collect candidate boarding stops: current stop + sibling stops in shared
      // groups + stops in neighboring StopGroups reachable by walking within
      // `maxWalkDistanceMeters`.
      final candidateStops = <String, int>{current.stopId: current.arrivalTime};

      if (groupsForStop != null) {
        for (final groupId in groupsForStop) {
          final group = cityData.stopGroups[groupId];
          if (group == null) continue;

          final transferReadyTime =
              current.arrivalTime + intraGroupTransferTime;
          if (transferReadyTime <= maxAllowedArrivalTime) {
            _addGroupCandidateStops(
              group: group,
              earliestReadyTime: transferReadyTime,
              excludeStopId: current.stopId,
              maxAllowedArrivalTime: maxAllowedArrivalTime,
              bestGroupExpansionTime: bestGroupExpansionTime,
              candidateStops: candidateStops,
            );
          }

          if (maxWalkDistanceMeters >= 0) {
            for (final neighborEntry in group.neighborDistances.entries) {
              final neighborGroupId = neighborEntry.key;
              final distanceMeters = neighborEntry.value;
              if (distanceMeters < 0 ||
                  distanceMeters > maxWalkDistanceMeters) {
                continue;
              }

              final neighborGroup = cityData.stopGroups[neighborGroupId];
              if (neighborGroup == null || neighborGroup.stops.isEmpty) {
                continue;
              }

              final walkTime = _walkDuration(distanceMeters);
              final walkReadyTime = current.arrivalTime + walkTime;
              if (walkReadyTime > maxAllowedArrivalTime) continue;

              _addGroupCandidateStops(
                group: neighborGroup,
                earliestReadyTime: walkReadyTime,
                excludeStopId: null,
                maxAllowedArrivalTime: maxAllowedArrivalTime,
                bestGroupExpansionTime: bestGroupExpansionTime,
                candidateStops: candidateStops,
              );
            }
          }
        }
      }

      for (final entry in candidateStops.entries) {
        final boardStopId = entry.key;
        final earliestBoardTime = entry.value;
        if (earliestBoardTime > maxAllowedArrivalTime) continue;

        final isDifferentStop = boardStopId != current.stopId;

        final outgoing = cityData.connectionsFromStop[boardStopId];
        if (outgoing == null || outgoing.isEmpty) {
          continue;
        }

        // Track best arrival/g pushed for each destination stop in this expansion
        // so later departures that don't improve arrival/cost aren't queued.
        final pushedArrivalByDest = <String, int>{};
        final pushedGByDest = <String, double>{};

        final startIdx = _firstConnectionIndex(outgoing, earliestBoardTime);
        for (var i = startIdx; i < outgoing.length; i++) {
          final conn = outgoing[i];

          // Since outgoing is sorted by departureTime, once departureTime exceeds
          // the allowed arrival window, no later connection here can arrive in time.
          if (conn.departureTime > maxAllowedArrivalTime) {
            break;
          }

          if (conn.arrivalTime < conn.departureTime ||
              conn.arrivalTime > maxAllowedArrivalTime) {
            continue;
          }

          final isSameTrip =
              !isDifferentStop &&
              currentTripId != null &&
              currentTripId == conn.tripId;

          if (!isDifferentStop &&
              !isSameTrip &&
              currentTripId != null &&
              conn.departureTime < current.arrivalTime + sameStopTransferTime) {
            continue;
          }

          final isTransfer = currentTripId != null && !isSameTrip;
          final totalTransfers = currentTransfers + (isTransfer ? 1 : 0);

          final elapsedFromStart = (conn.arrivalTime - startTime).toDouble();
          final newG = elapsedFromStart + (totalTransfers * transferPenalty);

          // Skip pushing dominated later departures to the same destination stop.
          final prevPushedArr = pushedArrivalByDest[conn.toStopId];
          final prevPushedG = pushedGByDest[conn.toStopId];
          if (prevPushedArr != null &&
              conn.arrivalTime >= prevPushedArr &&
              (transferPenalty == 0.0 ||
                  (prevPushedG != null && newG >= prevPushedG))) {
            continue;
          }

          final nextStateKey = '${conn.toStopId}|${conn.tripId}';
          final nextSettledG = settledBestG[nextStateKey];
          final nextSettledArr = settledBestArrival[nextStateKey];
          if (nextSettledG != null &&
              nextSettledArr != null &&
              newG >= nextSettledG &&
              conn.arrivalTime >= nextSettledArr) {
            continue;
          }

          if (prevPushedArr == null || conn.arrivalTime < prevPushedArr) {
            pushedArrivalByDest[conn.toStopId] = conn.arrivalTime;
          }
          if (prevPushedG == null || newG < prevPushedG) {
            pushedGByDest[conn.toStopId] = newG;
          }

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
    }

    return RouteSearchResult(found: false, startTime: startTime);
  }

  RouteLeg? _findFinalWalkLeg({
    required SearchNode currentNode,
    required Iterable<int> groupsForStop,
    required StopGroup goalGroup,
    required int maxAllowedArrivalTime,
  }) {
    if (goalGroup.stops.isEmpty) return null;

    final currentStop = cityData.stops[currentNode.stopId];
    RouteLeg? bestWalkLeg;

    for (final groupId in groupsForStop) {
      final group = cityData.stopGroups[groupId];
      if (group == null) continue;

      final distanceMeters = group.neighborDistances[goalGroup.id];
      if (distanceMeters == null ||
          distanceMeters < 0 ||
          distanceMeters > maxWalkDistanceMeters) {
        continue;
      }

      final walkTime = _walkDuration(distanceMeters);
      final walkArrivalTime = currentNode.arrivalTime + walkTime;
      if (walkArrivalTime > maxAllowedArrivalTime) continue;

      final targetStop = _closestStopInGroup(currentStop, goalGroup);
      if (bestWalkLeg == null || walkArrivalTime < bestWalkLeg.arrivalTime) {
        bestWalkLeg = RouteLeg.walk(
          fromStopId: currentNode.stopId,
          toStopId: targetStop.id,
          departureTime: currentNode.arrivalTime,
          arrivalTime: walkArrivalTime,
          walkDistanceMeters: distanceMeters,
        );
      }
    }

    return bestWalkLeg;
  }

  Stop _closestStopInGroup(Stop? fromStop, StopGroup group) {
    if (fromStop == null) return group.stops.first;

    var closest = group.stops.first;
    var bestDist = _haversineMeters(
      fromStop.latitude,
      fromStop.longitude,
      closest.latitude,
      closest.longitude,
    );

    for (var i = 1; i < group.stops.length; i++) {
      final candidate = group.stops[i];
      final dist = _haversineMeters(
        fromStop.latitude,
        fromStop.longitude,
        candidate.latitude,
        candidate.longitude,
      );
      if (dist < bestDist) {
        bestDist = dist;
        closest = candidate;
      }
    }
    return closest;
  }

  void _addGroupCandidateStops({
    required StopGroup group,
    required int earliestReadyTime,
    required String? excludeStopId,
    required int maxAllowedArrivalTime,
    required Map<int, int> bestGroupExpansionTime,
    required Map<String, int> candidateStops,
  }) {
    if (earliestReadyTime > maxAllowedArrivalTime) return;

    final prevExpansion = bestGroupExpansionTime[group.id];
    if (prevExpansion != null && earliestReadyTime >= prevExpansion) {
      return;
    }
    bestGroupExpansionTime[group.id] = earliestReadyTime;

    for (final stop in group.stops) {
      if (excludeStopId != null && stop.id == excludeStopId) continue;
      final existingTime = candidateStops[stop.id];
      if (existingTime == null || earliestReadyTime < existingTime) {
        candidateStops[stop.id] = earliestReadyTime;
      }
    }
  }

  int _walkDuration(int distanceMeters) {
    if (distanceMeters <= 0 ||
        walkSpeedMetersPerMinute <= 0 ||
        timeUnitSeconds <= 0) {
      return 0;
    }
    final walkSpeedMetersPerSecond = walkSpeedMetersPerMinute / 60.0;
    final walkSpeedPerTimeUnit = walkSpeedMetersPerSecond * timeUnitSeconds;
    return (distanceMeters / walkSpeedPerTimeUnit).ceil();
  }

  int _countTransfers(SearchNode node) {
    var transfers = 0;
    SearchNode? cursor = node;
    String? lastTripId;
    while (cursor?.incomingConnection != null) {
      final conn = cursor!.incomingConnection!;
      if (lastTripId != null && conn.tripId != lastTripId) {
        transfers++;
      }
      lastTripId = conn.tripId;
      cursor = cursor.parent;
    }
    return transfers;
  }

  double _heuristicToGroup(String currentStopId, StopGroup goalGroup) {
    final currentStop = cityData.stops[currentStopId];
    if (currentStop == null || maxSpeedMetersPerTimeUnit <= 0) {
      return 0.0;
    }

    double minDistanceMeters;
    if (goalGroup.stops.isNotEmpty && goalGroup.stops.length <= 16) {
      minDistanceMeters = double.infinity;
      for (final goalStop in goalGroup.stops) {
        final d = _haversineMeters(
          currentStop.latitude,
          currentStop.longitude,
          goalStop.latitude,
          goalStop.longitude,
        );
        if (d < minDistanceMeters) {
          minDistanceMeters = d;
        }
      }
    } else {
      minDistanceMeters = _haversineMeters(
        currentStop.latitude,
        currentStop.longitude,
        goalGroup.latitude,
        goalGroup.longitude,
      );
    }

    return minDistanceMeters / maxSpeedMetersPerTimeUnit;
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

  List<RouteLeg> _reconstructLegs(SearchNode goalNode) {
    final reversedLegs = <RouteLeg>[];
    SearchNode? cursor = goalNode;
    while (cursor?.incomingConnection != null) {
      reversedLegs.add(
        RouteLeg.transit(connection: cursor!.incomingConnection!),
      );
      cursor = cursor.parent;
    }
    return reversedLegs.reversed.toList(growable: false);
  }
}
