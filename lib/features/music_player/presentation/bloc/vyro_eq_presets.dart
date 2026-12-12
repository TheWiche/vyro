/// Curated audiophile Equalizer presets normalized in decibels [-6 dB .. +6 dB]
/// and scaled proportionally onto the Android device's actual Equalizer band count & range.
class VyroEqPreset {
  final String name;
  final List<double>
  gainsDb; // 5 anchor bands: Sub/Bass, LowMid, Mid, UpperMid, Treble
  final int recommendedBass;
  final int recommendedVirtualizer;

  const VyroEqPreset({
    required this.name,
    required this.gainsDb,
    this.recommendedBass = 0,
    this.recommendedVirtualizer = 0,
  });
}

const List<VyroEqPreset> kVyroEqualizerPresets = [
  VyroEqPreset(name: 'Plano', gainsDb: [0, 0, 0, 0, 0]),
  VyroEqPreset(
    name: 'Bass Boost',
    gainsDb: [6.5, 4.0, 0.5, 0.0, 1.0],
    recommendedBass: 550,
  ),
  VyroEqPreset(
    name: 'Pop',
    gainsDb: [-1.0, 2.5, 4.5, 3.0, -1.0],
    recommendedVirtualizer: 200,
  ),
  VyroEqPreset(
    name: 'Rock',
    gainsDb: [4.5, 2.0, -1.5, 3.0, 5.0],
    recommendedBass: 300,
    recommendedVirtualizer: 250,
  ),
  VyroEqPreset(
    name: 'Electrónica',
    gainsDb: [5.5, 3.0, 0.0, 2.5, 5.0],
    recommendedBass: 450,
    recommendedVirtualizer: 400,
  ),
  VyroEqPreset(
    name: 'Hip Hop',
    gainsDb: [6.0, 4.5, 0.0, 1.5, 3.0],
    recommendedBass: 600,
  ),
  VyroEqPreset(name: 'Vocal', gainsDb: [-2.0, 1.0, 5.0, 4.0, 1.5]),
  VyroEqPreset(
    name: 'Clásica',
    gainsDb: [3.5, 1.5, 0.0, 2.5, 4.0],
    recommendedVirtualizer: 350,
  ),
  VyroEqPreset(
    name: 'Acústica',
    gainsDb: [2.5, 2.0, 1.5, 3.0, 3.5],
    recommendedVirtualizer: 180,
  ),
];
