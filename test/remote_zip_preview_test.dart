import 'dart:convert';
import 'dart:typed_data';

import 'package:adnanload_mobile/services/remote_zip_preview.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List makeTail({int offset = 0, String name = 'ملف.txt', int size = 123,
    int flags = 0x801, int count = 1, int disk = 0}) {
  final filename = utf8.encode(name);
  final directoryLength = 46 + filename.length;
  final output = Uint8List(directoryLength + 22);
  final data = ByteData.sublistView(output);
  void u16(int p, int value) => data.setUint16(p, value, Endian.little);
  void u32(int p, int value) => data.setUint32(p, value, Endian.little);
  u32(0, 0x02014b50);
  u16(8, flags);
  u32(24, size);
  u16(28, filename.length);
  output.setRange(46, directoryLength, filename);
  final e = directoryLength;
  u32(e, 0x06054b50);
  u16(e + 4, disk);
  u16(e + 8, count);
  u16(e + 10, count);
  u32(e + 12, directoryLength);
  u32(e + 16, offset);
  return output;
}

void main() {
  test('reads UTF-8 name, size and encryption from nonzero remote offset', () {
    final data = RemoteZipPreview.parseTail(makeTail(offset: 95000), 95000);
    expect(data.count, 1);
    expect(data.totalSize, 123);
    expect(data.entries.single.name, 'ملف.txt');
    expect(data.entries.single.encrypted, isTrue);
  });
  test('rejects truncated and malformed data', () {
    expect(() => RemoteZipPreview.parseTail(Uint8List(21), 0), throwsFormatException);
    final broken = makeTail()..[0] = 0;
    expect(() => RemoteZipPreview.parseTail(broken, 0), throwsFormatException);
  });
  test('rejects multi-volume and oversized directory entry count', () {
    expect(() => RemoteZipPreview.parseTail(makeTail(disk: 1), 0), throwsFormatException);
    expect(() => RemoteZipPreview.parseTail(makeTail(count: 10001), 0), throwsFormatException);
  });
  test('rejects outside-tail directory and inconsistent count', () {
    expect(() => RemoteZipPreview.parseTail(makeTail(), 50), throwsFormatException);
    expect(() => RemoteZipPreview.parseTail(makeTail(count: 2), 0), throwsFormatException);
  });
  test('rejects ZIP64 size marker', () {
    expect(() => RemoteZipPreview.parseTail(makeTail(size: 0xffffffff), 0), throwsFormatException);
  });
  test('handles empty ZIP and strips directional override', () {
    final empty = Uint8List(22);
    ByteData.sublistView(empty).setUint32(0, 0x06054b50, Endian.little);
    expect(RemoteZipPreview.parseTail(empty, 0).count, 0);
    expect(RemoteZipPreview.parseTail(makeTail(name: 'abc\u202e.txt'), 0)
      .entries.single.name, 'abc�.txt');
  });
  test('rejects local address before network request', () async {
    await expectLater(RemoteZipPreview.inspect('http://127.0.0.1/a.zip'), throwsFormatException);
  });
}
