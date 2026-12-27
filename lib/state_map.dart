import 'dart:convert';
import 'dart:math';

/// US state borders (assets/us_states.json, simplified from US Census
/// boundaries) and a lookup from a point to the state it falls in.
/// Pure Dart so it can be tested; everything runs on the device, so no
/// location is ever sent anywhere.
class StateMap {
  final List<({String code, String name, List<List<List<double>>> rings})> _states;

  StateMap._(this._states);

  factory StateMap.fromJson(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return StateMap._([
      for (final s in j['states'] as List)
        (
          code: (s as Map<String, dynamic>)['code'] as String,
          name: s['name'] as String,
          rings: [
            for (final r in s['rings'] as List)
              [
                for (final p in r as List)
                  [((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()]
              ]
          ],
        )
    ]);
  }

  String? nameOf(String code) {
    for (final s in _states) {
      if (s.code == code) return s.name;
    }
    return null;
  }

  /// Two-letter code of the state at [lat], [lon], or null if the point
  /// isn't in (or within 150 km of) any state. The nearest-state fallback
  /// covers islands and coastline that the simplified borders leave out,
  /// such as Key West and the Outer Banks.
  String? stateAt(double lat, double lon) {
    for (final s in _states) {
      for (final ring in s.rings) {
        if (_inside(lon, lat, ring)) return s.code;
      }
    }
    String? best;
    var bestKm = 150.0;
    for (final s in _states) {
      for (final ring in s.rings) {
        for (final p in ring) {
          final d = _km(lat, lon, p[1], p[0]);
          if (d < bestKm) {
            bestKm = d;
            best = s.code;
          }
        }
      }
    }
    return best;
  }

  static bool _inside(double x, double y, List<List<double>> ring) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final xi = ring[i][0], yi = ring[i][1], xj = ring[j][0], yj = ring[j][1];
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  static double _km(double lat1, double lon1, double lat2, double lon2) {
    final x = (lon2 - lon1) * cos((lat1 + lat2) / 2 * pi / 180);
    final y = lat2 - lat1;
    return 111.32 * sqrt(x * x + y * y);
  }
}
