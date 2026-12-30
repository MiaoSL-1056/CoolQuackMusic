import 'dart:math' as math;

abstract final class DesktopAudioFilters {
  static const _maxDb = 24.0;

  static const _bandQ = 1.2;

  static List<String> build({
    required bool equalizerEnabled,
    required List<int> centerHz,
    required List<int> levelsMillibels,
    bool bassEnabled = false,
    double bassStrength = 0,
    bool surroundEnabled = false,
    double surroundStrength = 0,
    bool surroundAvailable = true,
  }) {
    final filters = <String>[];
    final hasEq =
        equalizerEnabled && centerHz.isNotEmpty && levelsMillibels.isNotEmpty;
    final bassDb = bassEnabled ? bassStrength.clamp(0.0, 1.0) * 12.0 : 0.0;
    final eqChain = _equalizerChain(
      centerHz,
      levelsMillibels,
      applyEq: hasEq,
      bassDb: bassDb,
    );
    if (eqChain != null) {
      filters.add(eqChain);
    }
    if (surroundAvailable && surroundEnabled && surroundStrength > 0) {
      final slev = (1 + 0.55 * surroundStrength.clamp(0.0, 1.0))
          .toStringAsFixed(3);
      filters.add('lavfi=[stereotools=slev=$slev]');
    }
    return filters;
  }

  static String? _equalizerChain(
    List<int> centerHz,
    List<int> levels, {
    required bool applyEq,
    required double bassDb,
  }) {
    final count = math.min(centerHz.length, levels.length);
    final segments = <String>[];
    for (var index = 0; index < count; index++) {
      final db = _bandDb(
        centerHz[index],
        applyEq ? levels[index] / 100.0 : 0,
        bassDb,
      );
      final gainText = db.toStringAsFixed(1);
      if (double.parse(gainText) == 0) {
        continue;
      }
      segments.add('equalizer=f=${centerHz[index]}:t=q:w=$_bandQ:g=$gainText');
    }
    if (segments.isEmpty) {
      return null;
    }
    return 'lavfi=[${segments.join(',')}]';
  }

  static double _bandDb(int hz, double eqDb, double bassDb) {
    final db = eqDb + _bassShelfDb(hz, bassDb);
    return db.clamp(-_maxDb, _maxDb);
  }

  static double _bassShelfDb(int hz, double bassDb) {
    if (bassDb <= 0) {
      return 0;
    }
    if (hz <= 31) {
      return bassDb;
    }
    if (hz <= 62) {
      return bassDb * 0.7;
    }
    if (hz <= 125) {
      return bassDb * 0.35;
    }
    return 0;
  }
}
