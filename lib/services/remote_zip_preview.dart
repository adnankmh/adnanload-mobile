import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/url_guard.dart';

class ZipPreviewEntry {
  final String name;
  final int size;
  final bool encrypted;
  const ZipPreviewEntry(this.name, this.size, this.encrypted);
}

class ZipPreviewResult {
  final int count;
  final int totalSize;
  final List<ZipPreviewEntry> entries;
  const ZipPreviewResult(this.count, this.totalSize, this.entries);
}

/// Reads only the bounded end of a ZIP. Never extracts or opens entries.
class RemoteZipPreview {
  static const maxTail = 1024 * 1024;
  static const maxEntries = 10000;
  static const visibleEntries = 200;

  static Future<ZipPreviewResult> inspect(String input) async {
    final uri = UrlGuard.validate(input);
    if (uri == null) throw const FormatException('Invalid URL');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    client.autoUncompress = false;
    try {
      return await _request(client, uri).timeout(const Duration(seconds: 25));
    } finally {
      client.close(force: true);
    }
  }

  static Future<ZipPreviewResult> _request(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri);
    // Do not forward credentials, follow arbitrary redirects, or accept
    // a full-file response from servers that ignore the Range request.
    request.followRedirects = false;
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=-$maxTail');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (response.statusCode != HttpStatus.partialContent) {
      throw const FormatException('HTTP range unavailable');
    }
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const FormatException('Encoded range unsupported');
    }
    final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
        .firstMatch(response.headers.value(HttpHeaders.contentRangeHeader) ?? '');
    if (range == null) throw const FormatException('Invalid Content-Range');
    final start = int.parse(range[1]!);
    final end = int.parse(range[2]!);
    final total = int.parse(range[3]!);
    final length = end - start + 1;
    if (total <= 0 || start < 0 || end != total - 1 ||
        length <= 0 || length > maxTail ||
        (response.contentLength >= 0 && response.contentLength != length)) {
      throw const FormatException('Unexpected range');
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (chunk.length > length - buffer.length) {
        throw const FormatException('Range exceeded');
      }
      buffer.add(chunk);
    }
    if (buffer.length != length) throw const FormatException('Truncated range');
    return parseTail(buffer.takeBytes(), start);
  }

  /// Parses standard single-volume ZIP central-directory metadata.
  /// ZIP64 and directories larger than the fetched tail are not supported.
  static ZipPreviewResult parseTail(Uint8List tail, int offset) {
    if (offset < 0 || tail.length < 22 || tail.length > maxTail) {
      throw const FormatException('Invalid ZIP tail');
    }
    final bytes = ByteData.sublistView(tail);
    int u16(int p) => bytes.getUint16(p, Endian.little);
    int u32(int p) => bytes.getUint32(p, Endian.little);
    var end = -1;
    final earliest = tail.length > 65557 ? tail.length - 65557 : 0;
    for (var i = tail.length - 22; i >= earliest; i--) {
      if (u32(i) == 0x06054b50 && i + 22 + u16(i + 20) == tail.length) {
        end = i;
        break;
      }
    }
    if (end < 0) throw const FormatException('ZIP directory missing');
    final count = u16(end + 10);
    final size = u32(end + 12);
    final start = u32(end + 16);
    if (u16(end + 4) != 0 || u16(end + 6) != 0 ||
        u16(end + 8) != count || count > maxEntries ||
        size == 0xffffffff || start == 0xffffffff) {
      throw const FormatException('ZIP64, multi-volume or large directory');
    }
    var p = start - offset;
    if (p < 0 || p > end || size > end - p || p + size != end) {
      throw const FormatException('Directory outside available range');
    }
    final entries = <ZipPreviewEntry>[];
    var totalSize = 0;
    for (var i = 0; i < count; i++) {
      if (end - p < 46 || u32(p) != 0x02014b50) {
        throw const FormatException('Invalid ZIP directory entry');
      }
      final flags = u16(p + 8);
      final entrySize = u32(p + 24);
      final nameSize = u16(p + 28);
      final next = p + 46 + nameSize + u16(p + 30) + u16(p + 32);
      if (nameSize == 0 || next > end || entrySize == 0xffffffff ||
          u32(p + 20) == 0xffffffff || u32(p + 42) == 0xffffffff ||
          u16(p + 34) != 0) {
        throw const FormatException('Unsupported ZIP entry');
      }
      totalSize += entrySize;
      if (i < visibleEntries) {
        final nameBytes = tail.sublist(p + 46, p + 46 + nameSize);
        // Non-UTF8 legacy ZIP names may be approximate; never use as paths.
        final decoded = (flags & 0x800) != 0
            ? utf8.decode(nameBytes, allowMalformed: true)
            : latin1.decode(nameBytes);
        final clean = decoded.replaceAll(
          RegExp(r'[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '�');
        entries.add(ZipPreviewEntry(
          String.fromCharCodes(clean.runes.take(300)), entrySize, (flags & 1) != 0));
      }
      p = next;
    }
    if (p != end) throw const FormatException('ZIP directory count mismatch');
    return ZipPreviewResult(count, totalSize, List.unmodifiable(entries));
  }
}
