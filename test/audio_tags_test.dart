import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/services/audio_tags.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 0xFF, 0xD9]);

Uint8List _box(String type, List<int> body) {
  final out = BytesBuilder();
  final head = ByteData(4)..setUint32(0, 8 + body.length);
  out.add(head.buffer.asUint8List());
  out.add(latin1.encode(type));
  out.add(body);
  return out.toBytes();
}

Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();

/// A minimal M4A with `moov` before `mdat`, whose single chunk offset points at
/// the audio bytes inside `mdat`.
Uint8List _m4a(List<int> audio, {bool fragmented = false}) {
  final ftyp = _box('ftyp', latin1.encode('M4A \x00\x00\x00\x00isomM4A '));
  Uint8List moov(int offset) {
    final stco = _box('stco', [..._u32(0), ..._u32(1), ..._u32(offset)]);
    final trak = _box('trak', _box('mdia', _box('minf', _box('stbl', stco))));
    return _box('moov', [
      ..._box('mvhd', List<int>.filled(100, 0)),
      ...trak,
      if (fragmented) ..._box('mvex', const []),
    ]);
  }

  final offset = ftyp.length + moov(0).length + 8;
  return Uint8List.fromList([...ftyp, ...moov(offset), ..._box('mdat', audio)]);
}

/// The bytes the (only) chunk offset of [file] points at.
List<int> _chunkAt(Uint8List file, int length) {
  final at = latin1.decode(file).indexOf('stco');
  final offset = ByteData.sublistView(file, at + 12, at + 16).getUint32(0);
  return file.sublist(offset, offset + length);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vyro_tags'));
  tearDown(() => dir.deleteSync(recursive: true));

  File write(String name, List<int> bytes) =>
      File('${dir.path}/$name')..writeAsBytesSync(bytes);

  const audio = [10, 20, 30, 40, 50];
  final tags = AudioTags(
    title: 'Canción Ñ — ✓',
    artist: 'Artista',
    album: 'Álbum',
    cover: _jpeg,
  );

  test('M4A keeps its audio reachable and reads back the tags', () async {
    // Downloads on Android are M4A even when named .mp3.
    final file = write('song.mp3', _m4a(audio));
    expect(await writeAudioTags(file, tags), isTrue);

    expect(_chunkAt(file.readAsBytesSync(), audio.length), audio);
    final read = (await readAudioTags(file))!;
    expect(read.title, tags.title);
    expect(read.artist, tags.artist);
    expect(read.album, tags.album);
    expect(read.cover, _jpeg);
  });

  test('tagging twice replaces the tags instead of stacking them', () async {
    final file = write('song.m4a', _m4a(audio));
    await writeAudioTags(file, tags);
    final size = file.lengthSync();
    await writeAudioTags(file, tags);
    expect(file.lengthSync(), size);
    expect(_chunkAt(file.readAsBytesSync(), audio.length), audio);
  });

  test('MP3 gets an ID3 header in front of the untouched audio', () async {
    final frames = [0xFF, 0xFB, 0x90, 0x00, ...audio];
    final file = write('song.mp3', frames);
    expect(await writeAudioTags(file, tags), isTrue);
    await writeAudioTags(file, tags);

    final out = file.readAsBytesSync();
    expect(out.sublist(0, 3), latin1.encode('ID3'));
    expect(out.sublist(out.length - frames.length), frames);
    expect(latin1.decode(out).split('APIC').length, 2, reason: 'one cover');
    final read = (await readAudioTags(file))!;
    expect(read.title, tags.title);
    expect(read.artist, tags.artist);
    expect(read.cover, _jpeg);
  });

  test('unknown containers and fragmented MP4 are left alone', () async {
    for (final bytes in [
      [0x1A, 0x45, 0xDF, 0xA3, 1, 2, 3], // WebM
      _m4a(audio, fragmented: true),
      <int>[],
    ]) {
      final file = write('x.webm', bytes);
      expect(await writeAudioTags(file, tags), isFalse);
      expect(file.readAsBytesSync(), bytes);
    }
    expect(dir.listSync().length, 1, reason: 'no temp files left behind');
  });
}
