import 'dart:math' as math;

import 'package:public_transport_assistant/api/generated/city_city_generated.dart'
    as city_fb;

class Stop {
  final String id;
  final String name;
  final double latitude;
  final double longitude;

  const Stop({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
  });

  Stop.fromFbs(city_fb.StopInfo stopInfo)
    : id = stopInfo.id ?? "",
      name = stopInfo.name ?? "",
      latitude = stopInfo.location?.latitude ?? 0,
      longitude = stopInfo.location?.longitude ?? 0;

  /// Straight-line distance in meters to [other].
  double distanceMetersTo(Stop other) {
    const earthRadiusMeters = 6371000.0;
    final dLat = _degToRad(other.latitude - latitude);
    final dLon = _degToRad(other.longitude - longitude);
    final lat1 = _degToRad(latitude);
    final lat2 = _degToRad(other.latitude);

    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);
}

class StopGroup {
  final int id;
  final String name;
  final double latitude;
  final double longitude;
  final List<Stop> stops;

  /// Maps neighboring [StopGroup.id] to distance (in meters).
  final Map<int, int> neighborDistances;

  const StopGroup({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.stops,
    this.neighborDistances = const {},
  });

  StopGroup.fromFbs(
    city_fb.StopGroup stopGroup,
    this.id,
    this.stops, {
    this.neighborDistances = const {},
  }) : name = stopGroup.name ?? "",
       latitude = stopGroup.center?.latitude ?? 0,
       longitude = stopGroup.center?.longitude ?? 0;

  StopGroup copyWith({
    int? id,
    String? name,
    double? latitude,
    double? longitude,
    List<Stop>? stops,
    Map<int, int>? neighborDistances,
  }) {
    return StopGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      stops: stops ?? this.stops,
      neighborDistances: neighborDistances ?? this.neighborDistances,
    );
  }
}

class TripStop {
  final String stopId;
  final int arrivalTime;
  final int departureTime;

  const TripStop({
    required this.stopId,
    required this.arrivalTime,
    required this.departureTime,
  });

  TripStop.fromFbs(city_fb.TripStop tripStop)
    : stopId = tripStop.stopId ?? "",
      arrivalTime = tripStop.arrivalTime,
      departureTime = tripStop.departureTime;
}

class Trip {
  final String id;
  final String destination;
  final List<TripStop> stops;

  const Trip({
    required this.id,
    required this.destination,
    required this.stops,
  });

  Trip.fromFbs(city_fb.Trip trip)
    : id = trip.id ?? "",
      destination = trip.destination ?? "",
      stops = trip.stops?.map(TripStop.fromFbs).toList() ?? const [];
}

class Route {
  final int id;
  final String name;
  final List<Trip> trips;

  const Route({required this.id, required this.name, required this.trips});

  Route.fromFbs(city_fb.Route route, this.id)
    : name = route.name ?? "",
      trips = route.trips?.map(Trip.fromFbs).toList() ?? const [];
}

/// Directed edge between two consecutive stops on a single trip.
class TransitConnection {
  final int routeId;
  final String tripId;
  final String fromStopId;
  final String toStopId;
  final int departureTime;
  final int arrivalTime;

  const TransitConnection({
    required this.routeId,
    required this.tripId,
    required this.fromStopId,
    required this.toStopId,
    required this.departureTime,
    required this.arrivalTime,
  });

  int get travelDuration =>
      arrivalTime >= departureTime ? arrivalTime - departureTime : 0;
}
