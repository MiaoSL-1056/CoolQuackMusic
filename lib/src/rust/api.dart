// ignore_for_file: invalid_use_of_internal_member, unused_import, unnecessary_import

import 'frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'services/identify.dart';
import 'services/local_media.dart';

Future<Engine> createEngine({required String dataDir}) =>
    RustLib.instance.api.crateApiCreateEngine(dataDir: dataDir);

Future<String> engineRequest({
  required Engine engine,
  required String method,
  required String path,
  required String query,
  String? body,
}) => RustLib.instance.api.crateApiEngineRequest(
  engine: engine,
  method: method,
  path: path,
  query: query,
  body: body,
);

Future<void> engineSetSession({
  required Engine engine,
  required String userid,
  required String token,
  required String t1,
}) => RustLib.instance.api.crateApiEngineSetSession(
  engine: engine,
  userid: userid,
  token: token,
  t1: t1,
);

Stream<LoudnessEvent> analyzeLoudness({required String url}) =>
    RustLib.instance.api.crateApiAnalyzeLoudness(url: url);

Future<void> cancelLoudnessAnalysis() =>
    RustLib.instance.api.crateApiCancelLoudnessAnalysis();

Future<String?> readLocalLyrics({required String path}) =>
    RustLib.instance.api.crateApiReadLocalLyrics(path: path);

Future<Uint8List?> readLocalCover({required String path}) =>
    RustLib.instance.api.crateApiReadLocalCover(path: path);

Future<String?> readLocalLyricsFromBytes({required List<int> data}) =>
    RustLib.instance.api.crateApiReadLocalLyricsFromBytes(data: data);

Stream<ScanEvent> scanLocalMedia({required List<String> roots}) =>
    RustLib.instance.api.crateApiScanLocalMedia(roots: roots);

Future<void> cancelLocalScan() =>
    RustLib.instance.api.crateApiCancelLocalScan();

Future<List<IdentifyCandidate>> identifyMusic({
  required Engine engine,
  required List<int> pcm,
}) => RustLib.instance.api.crateApiIdentifyMusic(engine: engine, pcm: pcm);

Future<void> identifyStartCapture({required String source}) =>
    RustLib.instance.api.crateApiIdentifyStartCapture(source: source);

Future<Uint8List> identifyCaptureSnapshot({required int durationMs}) => RustLib
    .instance
    .api
    .crateApiIdentifyCaptureSnapshot(durationMs: durationMs);

Future<void> identifyCancelCapture() =>
    RustLib.instance.api.crateApiIdentifyCancelCapture();

abstract class Engine implements RustOpaqueInterface {}

class LoudnessEvent {
  final double lufs;

  final PlatformInt64 analyzedMs;

  final bool isFinal;

  final String? failure;

  const LoudnessEvent({
    required this.lufs,
    required this.analyzedMs,
    required this.isFinal,
    this.failure,
  });

  @override
  int get hashCode =>
      lufs.hashCode ^ analyzedMs.hashCode ^ isFinal.hashCode ^ failure.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LoudnessEvent &&
          runtimeType == other.runtimeType &&
          lufs == other.lufs &&
          analyzedMs == other.analyzedMs &&
          isFinal == other.isFinal &&
          failure == other.failure;
}

class ScanEvent {
  final int done;
  final int total;

  final List<LocalSongEntry>? entries;

  final String? failure;

  const ScanEvent({
    required this.done,
    required this.total,
    this.entries,
    this.failure,
  });

  @override
  int get hashCode =>
      done.hashCode ^ total.hashCode ^ entries.hashCode ^ failure.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScanEvent &&
          runtimeType == other.runtimeType &&
          done == other.done &&
          total == other.total &&
          entries == other.entries &&
          failure == other.failure;
}
