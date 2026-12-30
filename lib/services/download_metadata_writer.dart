import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/music_models.dart';
import 'audio_file_format.dart';
import 'flac_tag_writer.dart';
import 'id3_tag_writer.dart';
import 'lrc_formatter.dart';

class DownloadMetadataResult {
  const DownloadMetadataResult({
    required this.tagsWritten,
    required this.lyricsEmbedded,
    required this.sidecarWritten,
  });

  final bool tagsWritten;

  final bool lyricsEmbedded;

  final bool sidecarWritten;
}

abstract final class DownloadMetadataWriter {
  static Future<DownloadMetadataResult> write({
    required String filePath,
    required Song song,
    String? lyricsText,
    bool saveLyricsFile = false,
    bool saveCoverFile = false,
    Uint8List? coverBytes,
  }) async {
    var tagsWritten = false;
    var cover = coverBytes;
    if (cover != null && !_isCoverImage(cover)) cover = null;
    final hasLyrics = lyricsText != null && lyricsText.trim().isNotEmpty;

    try {
      final format = await inspectAudioFile(filePath);
      switch (format.format) {
        case AudioFileFormat.mp3:
          tagsWritten = await Id3TagWriter.injectMetadata(
            filePath: filePath,
            song: song,
            coverBytes: cover,
            lyricsText: hasLyrics ? lyricsText : null,
          );
        case AudioFileFormat.flac:
          tagsWritten = await FlacTagWriter.injectMetadata(
            filePath: filePath,
            song: song,
            coverBytes: cover,
            lyricsText: hasLyrics ? lyricsText : null,
          );
        case AudioFileFormat.unsupported:
          break;
      }
    } catch (error) {
      debugPrint('[Download] 嵌入元数据失败（已忽略）: $error');
    }

    if (saveCoverFile && coverBytes != null) {
      try {
        final base = filePath.replaceFirst(RegExp(r'\.[^./\\]+$'), '');
        final coverFile = File('$base.jpg');
        await coverFile.writeAsBytes(coverBytes, flush: true);
      } catch (error) {
        debugPrint('[Download] 保存封面失败（已忽略）: $error');
      }
    }

    var sidecarWritten = false;

    if (hasLyrics && (saveLyricsFile || !tagsWritten)) {
      final sidecar = File(lyricsFilePath(filePath));
      final temporary = File('${sidecar.path}.tmp');
      try {
        await temporary.writeAsString(lyricsText, encoding: utf8, flush: true);
        await temporary.rename(sidecar.path);
        sidecarWritten = true;
      } catch (error) {
        debugPrint('[Download] 写入 LRC 失败（已忽略）: $error');
      } finally {
        try {
          if (await temporary.exists()) await temporary.delete();
        } catch (_) {}
      }
    }

    return DownloadMetadataResult(
      tagsWritten: tagsWritten,
      lyricsEmbedded: hasLyrics && tagsWritten,
      sidecarWritten: sidecarWritten,
    );
  }

  static String lyricsFilePath(String filePath) {
    final slash = filePath.lastIndexOf(RegExp(r'[/\\]'));
    final dot = filePath.lastIndexOf('.');
    final stem = dot > slash ? filePath.substring(0, dot) : filePath;
    return '$stem.lrc';
  }

  static bool _isCoverImage(Uint8List bytes) =>
      (bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4e &&
          bytes[3] == 0x47 &&
          bytes[4] == 0x0d &&
          bytes[5] == 0x0a &&
          bytes[6] == 0x1a &&
          bytes[7] == 0x0a) ||
      (bytes.length >= 3 &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[2] == 0xff);
}

String downloadLyricsText(List<LyricLine> lyrics) {
  final lines = <String>[];
  for (final line in lyrics) {
    final stamp = '[${LrcFormatter.formatTimestamp(line.time)}]';
    for (final text in [line.text, line.translation]) {
      if (text == null || text.trim().isEmpty) continue;
      lines.add('$stamp${text.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
    }
  }
  return lines.isEmpty ? '' : '${lines.join('\n')}\n';
}
