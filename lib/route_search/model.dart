import 'package:public_transport_assistant/api/model.dart';

class RouteSearchResult {
  final bool found;
  final int startTime;
  final int? arrivalTime;
  final List<TransitConnection> legs;

  const RouteSearchResult({
    required this.found,
    required this.startTime,
    this.arrivalTime,
    this.legs = const [],
  });

  int? get totalDuration =>
      arrivalTime != null ? arrivalTime! - startTime : null;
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
