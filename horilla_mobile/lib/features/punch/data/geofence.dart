/// Geo-fence arithmetic.
///
/// Kept separate from anything that touches hardware so it can be tested
/// properly: distance is pure maths, and it is the part that decides whether
/// someone is allowed to clock in.
///
/// The server is still the authority -- it re-checks the coordinates it is
/// sent and refuses an out-of-fence punch (and, since the fail-closed fix,
/// refuses one it cannot evaluate). This exists so the app can tell someone
/// *before* they tap, rather than after a round trip.
library;

import 'dart:math' as math;

import '../../home/data/home_models.dart';

/// Mean Earth radius in metres, which is what geopy's `geodesic` approximates
/// closely enough at fence distances (tens to hundreds of metres).
const double _earthRadiusMetres = 6371008.8;

/// Great-circle distance between two points, in metres.
///
/// Haversine rather than a flat approximation: a flat one is fine at 100 m
/// and wrong near the poles or across the date line, and being wrong about a
/// fence is the whole failure mode here.
double distanceInMetres({
  required double fromLatitude,
  required double fromLongitude,
  required double toLatitude,
  required double toLongitude,
}) {
  double radians(double degrees) => degrees * math.pi / 180.0;

  final dLat = radians(toLatitude - fromLatitude);
  final dLon = radians(toLongitude - fromLongitude);
  final lat1 = radians(fromLatitude);
  final lat2 = radians(toLatitude);

  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
  final c = 2 * math.asin(math.min(1, math.sqrt(a)));
  return _earthRadiusMetres * c;
}

/// Where the caller stands relative to the fence.
class FencePosition {
  const FencePosition({
    required this.distanceFromCentre,
    required this.radius,
    this.siteName,
    this.severalSites = false,
  });

  final double distanceFromCentre;
  final double radius;

  /// The place measured against, when it has a name worth saying.
  final String? siteName;

  /// Whether the employee has more than one place to punch from.
  final bool severalSites;

  bool get isInside => distanceFromCentre <= radius;

  /// How far outside, in metres. Zero when inside.
  double get metresOutside => isInside ? 0 : distanceFromCentre - radius;

  /// Short human phrase for the punch screen.
  String get description {
    final named = severalSites && siteName != null;
    if (isInside) {
      return named
          ? 'Inside $siteName · ${formatDistance(radius - distanceFromCentre)} '
                'from its edge'
          : 'Inside the fence · ${formatDistance(radius - distanceFromCentre)} '
                'from its edge';
    }
    return named
        ? '${formatDistance(metresOutside)} from the nearest place, $siteName'
        : '${formatDistance(metresOutside)} outside the fence';
  }
}

/// "40 m", "1.2 km", "274 km". Metres stop being readable past a kilometre:
/// "274015m" was the real output on a device a long way from its fence.
String formatDistance(double metres) {
  final m = metres < 0 ? 0.0 : metres;
  if (m < 1000) return '${m.round()} m';
  if (m < 10000) return '${(m / 1000).toStringAsFixed(1)} km';
  return '${(m / 1000).round()} km';
}

FencePosition? evaluateFence({
  required double? fenceLatitude,
  required double? fenceLongitude,
  required int? radiusInMetres,
  required double latitude,
  required double longitude,
}) {
  if (fenceLatitude == null ||
      fenceLongitude == null ||
      radiusInMetres == null ||
      radiusInMetres <= 0) {
    return null;
  }

  return FencePosition(
    distanceFromCentre: distanceInMetres(
      fromLatitude: fenceLatitude,
      fromLongitude: fenceLongitude,
      toLatitude: latitude,
      toLongitude: longitude,
    ),
    radius: radiusInMetres.toDouble(),
  );
}

/// Where the caller stands relative to a set of places they may punch from.
///
/// Inside any one of them is enough, as on the server. When inside several,
/// the one they are deepest in is reported; when inside none, the nearest.
/// Null when there is nothing to measure against.
FencePosition? evaluateSites({
  required List<GeofenceSite> sites,
  required double latitude,
  required double longitude,
}) {
  FencePosition? best;
  for (final site in sites) {
    if (site.radiusInMeters <= 0) continue;
    final position = FencePosition(
      distanceFromCentre: distanceInMetres(
        fromLatitude: site.latitude,
        fromLongitude: site.longitude,
        toLatitude: latitude,
        toLongitude: longitude,
      ),
      radius: site.radiusInMeters.toDouble(),
      siteName: site.name,
      severalSites: sites.length > 1,
    );
    if (best == null || _better(position, best)) best = position;
  }
  return best;
}

/// Inside beats outside; between two insides the deeper wins, between two
/// outsides the nearer.
bool _better(FencePosition candidate, FencePosition best) {
  if (candidate.isInside != best.isInside) return candidate.isInside;
  if (candidate.isInside) {
    return candidate.radius - candidate.distanceFromCentre >
        best.radius - best.distanceFromCentre;
  }
  return candidate.metresOutside < best.metresOutside;
}
