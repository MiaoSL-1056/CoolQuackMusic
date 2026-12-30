import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/music_models.dart';

class Id3TagWriter {
  Id3TagWriter._();

  static const String tempSuffix = '.id3.tmp';

  static const int maxCoverBytes = 4 * 1024 * 1024;

  static Future<bool> injectMetadata({
    required String filePath,
    required Song song,
    Uint8List? coverBytes,
    String? lyricsText,
  }) async {
    if (!filePath.toLowerCase().endsWith('.mp3')) return false;

    final file = File(filePath);
    try {
      if (!await file.exists()) return false;

      final frames = _buildFrames(
        song: song,
        coverBytes: coverBytes,
        lyricsText: lyricsText,
      );
      if (frames.isEmpty) return false;

      final fileLength = await file.length();

      final audioOffset = await _existingTagEnd(file, fileLength);

      final tagBytes = BytesBuilder(copy: false)
        ..add(_buildId3Header(frames.length))
        ..add(frames);

      final tmp = File('$filePath$tempSuffix');
      var renamed = false;
      try {
        final sink = tmp.openWrite();
        try {
          sink.add(tagBytes.takeBytes());

          if (audioOffset < fileLength) {
            await sink.addStream(file.openRead(audioOffset));
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        await tmp.rename(filePath);
        renamed = true;
        return true;
      } finally {
        if (!renamed) {
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {}
        }
      }
    } catch (error) {
      debugPrint('[Id3TagWriter] 写入 ID3 标签失败（已忽略，不影响下载）: $error');
      return false;
    }
  }

  static Uint8List _buildFrames({
    required Song song,
    Uint8List? coverBytes,
    String? lyricsText,
  }) {
    final frames = BytesBuilder(copy: false);

    if (song.title.trim().isNotEmpty) {
      frames.add(_buildTextFrame('TIT2', song.title));
    }
    if (song.artist.trim().isNotEmpty) {
      frames.add(_buildTextFrame('TPE1', song.artist));
    }
    final albumName = song.albumName;
    if (albumName != null && albumName.trim().isNotEmpty) {
      frames.add(_buildTextFrame('TALB', albumName));
    }

    final apic = coverBytes == null ? null : _buildApicFrame(coverBytes);
    if (apic != null) frames.add(apic);

    if (lyricsText != null && lyricsText.trim().isNotEmpty) {
      frames.add(_buildUsltFrame(lyricsText));
    }

    return frames.takeBytes();
  }

  static Uint8List _buildId3Header(int tagDataLength) {
    final header = Uint8List(10);
    header[0] = 0x49;
    header[1] = 0x44;
    header[2] = 0x33;
    header[3] = 0x03;
    header[4] = 0x00;
    header[5] = 0x00;
    header[6] = (tagDataLength >> 21) & 0x7F;
    header[7] = (tagDataLength >> 14) & 0x7F;
    header[8] = (tagDataLength >> 7) & 0x7F;
    header[9] = tagDataLength & 0x7F;
    return header;
  }

  static Uint8List _buildTextFrame(String frameId, String text) {
    final payload = BytesBuilder(copy: false)
      ..addByte(0x01)
      ..add(_encodeUtf16LeWithBom(text));
    return _packFrame(frameId, payload.takeBytes());
  }

  static Uint8List? _buildApicFrame(Uint8List imageBytes) {
    if (imageBytes.isEmpty || imageBytes.length > maxCoverBytes) return null;
    final mimeType = _imageMimeType(imageBytes);
    if (mimeType == null) return null;

    final payload = BytesBuilder(copy: false)
      ..addByte(0x00)
      ..add(ascii.encode(mimeType))
      ..addByte(0x00)
      ..addByte(0x03)
      ..addByte(0x00)
      ..add(imageBytes);
    return _packFrame('APIC', payload.takeBytes());
  }

  static Uint8List _buildUsltFrame(String lyrics) {
    final payload = BytesBuilder(copy: false)
      ..addByte(0x01)
      ..add(const <int>[0x7A, 0x68, 0x6F])
      ..add(const <int>[0x00, 0x00])
      ..add(_encodeUtf16LeWithBom(lyrics));
    return _packFrame('USLT', payload.takeBytes());
  }

  static Uint8List _packFrame(String frameId, Uint8List payload) {
    final frame = Uint8List(10 + payload.length);
    frame.setRange(0, 4, ascii.encode(frameId));
    final size = payload.length;
    frame[4] = (size >> 24) & 0xFF;
    frame[5] = (size >> 16) & 0xFF;
    frame[6] = (size >> 8) & 0xFF;
    frame[7] = size & 0xFF;
    frame[8] = 0x00;
    frame[9] = 0x00;
    frame.setRange(10, frame.length, payload);
    return frame;
  }

  static Uint8List _encodeUtf16LeWithBom(String text) {
    final bytes = Uint8List(2 + text.length * 2);
    bytes[0] = 0xFF;
    bytes[1] = 0xFE;
    var offset = 2;
    for (final unit in text.codeUnits) {
      bytes[offset++] = unit & 0xFF;
      bytes[offset++] = (unit >> 8) & 0xFF;
    }
    return bytes;
  }

  static int existingTagLengthSync(File file) {
    try {
      final fileLength = file.lengthSync();
      if (fileLength < 10) return 0;
      final reader = file.openSync();
      try {
        final head = reader.readSync(10);
        return _tagEndFromHeader(head, fileLength);
      } finally {
        try {
          reader.closeSync();
        } catch (_) {}
      }
    } catch (_) {
      return 0;
    }
  }

  static Future<int> _existingTagEnd(File file, int fileLength) async {
    if (fileLength < 10) return 0;
    RandomAccessFile? reader;
    try {
      reader = await file.open();
      final head = await reader.read(10);
      return _tagEndFromHeader(head, fileLength);
    } catch (_) {
      return 0;
    } finally {
      try {
        await reader?.close();
      } catch (_) {}
    }
  }

  static int _tagEndFromHeader(List<int> head, int fileLength) {
    if (fileLength < 10 || head.length < 10) return 0;

    if (head[0] != 0x49 || head[1] != 0x44 || head[2] != 0x33) return 0;
    final majorVersion = head[3];

    if (majorVersion == 0xFF || majorVersion > 0x04) return 0;
    final tagDataLength = _decodeSynchsafe(head[6], head[7], head[8], head[9]);
    var end = 10 + tagDataLength;

    if (majorVersion == 0x04 && (head[5] & 0x10) != 0) {
      end += 10;
    }
    if (end > fileLength) return 0;
    return end;
  }

  static int _decodeSynchsafe(int b0, int b1, int b2, int b3) {
    return ((b0 & 0x7F) << 21) |
        ((b1 & 0x7F) << 14) |
        ((b2 & 0x7F) << 7) |
        (b3 & 0x7F);
  }

  static String? _imageMimeType(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    return null;
  }
}
