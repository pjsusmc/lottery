/// States whose scratch-offs the app can show. Pure Dart (no Flutter), so
/// the data collector in tool/ can use it too.
library;

class ScratchState {
  final String code; // "NC"
  final String name; // "North Carolina"
  final String lottery; // short name of the official source

  /// false when the state only publishes top prizes (no return estimates).
  final bool fullData;

  const ScratchState(this.code, this.name, this.lottery, {this.fullData = true});

  /// File written by tool/fetch_data.dart, e.g. scratch_tx.json.
  String get dataFile => 'scratch_${code.toLowerCase()}.json';
}

const scratchStates = [
  ScratchState('NC', 'North Carolina', 'nclottery.com'),
  ScratchState('SC', 'South Carolina', 'sceducationlottery.com'),
  ScratchState('GA', 'Georgia', 'galottery.com', fullData: false),
  ScratchState('FL', 'Florida', 'floridalottery.com'),
  ScratchState('MS', 'Mississippi', 'mslottery.com'),
  ScratchState('TX', 'Texas', 'texaslottery.com'),
  ScratchState('VA', 'Virginia', 'valottery.com'),
  ScratchState('NY', 'New York', 'nylottery.ny.gov'),
  ScratchState('CA', 'California', 'calottery.com'),
  ScratchState('OK', 'Oklahoma', 'oklottery.com'),
  ScratchState('PA', 'Pennsylvania', 'palottery.pa.gov'),
  ScratchState('OH', 'Ohio', 'ohiolottery.com'),
  ScratchState('KY', 'Kentucky', 'kylottery.com'),
];

ScratchState scratchStateByCode(String? code) =>
    scratchStates.firstWhere((s) => s.code == code, orElse: () => scratchStates.first);

/// Where the published data lives (GitHub Pages, filled by the daily job).
/// The web version reads the copy next to itself instead.
const publishedDataUrl = 'https://pjsusmc.github.io/lottery/data';
