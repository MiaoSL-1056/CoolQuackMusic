// ignore_for_file: invalid_use_of_internal_member, unused_import, unnecessary_import

import '../frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

class LoudnessProgress {
  final double lufs;

  final PlatformInt64 analyzedMs;

  final bool isFinal;

  const LoudnessProgress({
    required this.lufs,
    required this.analyzedMs,
    required this.isFinal,
  });

  @override
  int get hashCode => lufs.hashCode ^ analyzedMs.hashCode ^ isFinal.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LoudnessProgress &&
          runtimeType == other.runtimeType &&
          lufs == other.lufs &&
          analyzedMs == other.analyzedMs &&
          isFinal == other.isFinal;
}

class LoudnessResult {
  final double lufs;
  final int sampleRate;
  final PlatformInt64 analyzedMs;

  const LoudnessResult({
    required this.lufs,
    required this.sampleRate,
    required this.analyzedMs,
  });

  @override
  int get hashCode => lufs.hashCode ^ sampleRate.hashCode ^ analyzedMs.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LoudnessResult &&
          runtimeType == other.runtimeType &&
          lufs == other.lufs &&
          sampleRate == other.sampleRate &&
          analyzedMs == other.analyzedMs;
}
