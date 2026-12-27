import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nc_lottery_picker/state_map.dart';

void main() {
  final map = StateMap.fromJson(File('assets/us_states.json').readAsStringSync());

  test('finds the state for cities, including near borders and coasts', () {
    const cases = {
      'Charlotte NC': (35.227, -80.843, 'NC'),
      'Fort Mill SC (just over the NC line)': (35.007, -80.945, 'SC'),
      'Danville VA (just over the NC line)': (36.586, -79.395, 'VA'),
      'Atlanta GA': (33.749, -84.388, 'GA'),
      'Nashville TN': (36.16, -86.78, 'TN'),
      'Jackson MS': (32.30, -90.18, 'MS'),
      'Dallas TX': (32.78, -96.80, 'TX'),
      'Pensacola FL': (30.42, -87.22, 'FL'),
      'Mobile AL': (30.69, -88.04, 'AL'),
      'Key West FL (island)': (24.555, -81.78, 'FL'),
      'Outer Banks NC (island)': (35.91, -75.60, 'NC'),
    };
    cases.forEach((place, c) {
      expect(map.stateAt(c.$1, c.$2), c.$3, reason: place);
    });
  });

  test('far out at sea is no state', () {
    expect(map.stateAt(33.0, -70.0), isNull);
  });

  test('names', () {
    expect(map.nameOf('VA'), 'Virginia');
    expect(map.nameOf('ZZ'), isNull);
  });
}
