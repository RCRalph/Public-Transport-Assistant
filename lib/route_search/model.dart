import 'package:public_transport_assistant/api/model.dart';

class RouteLeg {
  final bool isWalk;
  final String fromStopId;
  final String toStopId;
  final int departureTime;
  final int arrivalTime;
  final int? walkDistanceMeters;
  final TransitConnection? connection;

  RouteLeg.transit({required TransitConnection this.connection})
    : isWalk = false,
      fromStopId = connection.fromStopId,
      toStopId = connection.toStopId,
      departureTime = connection.departureTime,
      arrivalTime = connection.arrivalTime,
      walkDistanceMeters = null;

  const RouteLeg.walk({
    required this.fromStopId,
    required this.toStopId,
    required this.departureTime,
    required this.arrivalTime,
    required this.walkDistanceMeters,
  }) : isWalk = true,
       connection = null;
}

class RouteSearchResult {
  final bool found;
  final int startTime;
  final int? arrivalTime;
  final List<RouteLeg> legs;

  const RouteSearchResult({
    required this.found,
    required this.startTime,
    this.arrivalTime,
    this.legs = const [],
  });

  int? get totalDuration {
    final arr = arrivalTime;
    if (arr == null) return null;
    return arr - startTime;
  }

  bool get hasWalk => legs.any((leg) => leg.isWalk);

  bool get isEmpty => legs.isEmpty;

  bool get isNotEmpty => legs.isNotEmpty;

  int get routeLength => legs.length;

  List<TransitConnection> get transitConnections => legs
      .where((leg) => !leg.isWalk && leg.connection != null)
      .map((leg) => leg.connection!)
      .toList(growable: false);

  bool equals(RouteSearchResult other) {
    if (identical(this, other)) return true;

    if (legs.length != other.legs.length) return false;

    for (var i = 0; i < legs.length; i++) {
      if (legs[i].fromStopId != other.legs[i].fromStopId ||
          legs[i].toStopId != other.legs[i].toStopId ||
          legs[i].connection != other.legs[i].connection ||
          legs[i].departureTime != other.legs[i].departureTime ||
          legs[i].arrivalTime != other.legs[i].arrivalTime) {
        return false;
      }
    }

    return true;
  }
}

class SearchNode implements Comparable<SearchNode> {
  final String stopId;
  final int arrivalTime;
  final double gScore;
  final double fScore;
  final SearchNode? parent;
  final TransitConnection? incomingConnection;

  const SearchNode({
    required this.stopId,
    required this.arrivalTime,
    required this.gScore,
    required this.fScore,
    this.parent,
    this.incomingConnection,
  });

  @override
  int compareTo(SearchNode other) {
    final byF = fScore.compareTo(other.fScore);
    if (byF != 0) return byF;
    return arrivalTime.compareTo(other.arrivalTime);
  }
}
