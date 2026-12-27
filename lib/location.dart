import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart';

import 'state_map.dart';

/// Finds which US state the device is in. Asks for approximate location
/// only; the lookup happens on the device using the bundled state borders.
class StateLocator {
  StateLocator._();
  static final instance = StateLocator._();

  StateMap? _map;

  Future<StateMap> map() async =>
      _map ??= StateMap.fromJson(await rootBundle.loadString('assets/us_states.json'));

  /// The state's code and name, or null when location is off, not allowed,
  /// or unavailable. Never throws, and always finishes within about 25
  /// seconds (some browsers and Windows never answer when location is off).
  Future<({String code, String name})?> currentState() =>
      _locate().timeout(const Duration(seconds: 25), onTimeout: () => null).catchError((_) => null);

  Future<({String code, String name})?> _locate() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      return null;
    }
    // A recent fix is good enough and instant (not available on the web).
    Position? pos = kIsWeb ? null : await Geolocator.getLastKnownPosition().catchError((_) => null);
    pos ??= await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low, // a few km is plenty to tell the state
        timeLimit: Duration(seconds: 15),
      ),
    );
    final m = await map();
    final code = m.stateAt(pos.latitude, pos.longitude);
    if (code == null) return null;
    return (code: code, name: m.nameOf(code) ?? code);
  }
}
