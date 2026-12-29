import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Song information kept inside the audio file itself, so it survives going
/// offline, clearing data and reinstalling the app.
///
/// Two containers are written: MP4/M4A (what YouTube audio is; older downloads
/// named `.mp3` are this too) and real MP3 (ID3v2.3). Anything else is left
/// alone.
class AudioTags {
  final String? title;
  final String? artist;
  final String? album;
  final Uint8List? cover;

  const AudioTags({this.title, this.artist, this.album, this.cover});
}

enum _Container { mp4, mp3, other }

/// `moov` holds only the index of the file; anything bigger is not sane.
const int _maxMoovBytes = 32 * 1024 * 1024;

_Container _sniff(Uint8List head) {
  if (head.length >= 8 && latin1.decode(head.sublist(4, 8)) == 'ftyp') {
    return _Container.mp4;
  }
  if (head.length >= 3 && latin1.decode(head.sublist(0, 3)) == 'ID3') {
    return _Container.mp3;
  }
  // MPEG audio frame sync, excluding AAC ADTS (layer bits 00).
  if (head.length >= 2 &&
      head[0] == 0xFF &&
      (head[1] & 0xE0) == 0xE0 &&
      (head[1] & 0x06) != 0) {
    return _Container.mp3;
  }
  return _Container.other;
}

/// Whether [file] is in a format [writeAudioTags] can write.
Future<bool> isTaggableAudio(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    return _sniff(await input.read(12)) != _Container.other;
  } catch (_) {
    return false;
  } finally {
    try {
      await input?.close();
    } catch (_) {}
  }
}

/// Writes [tags] into [file]. Returns false (file untouched) when the format is
/// not supported or anything fails. The rewrite goes to a sibling file that
/// replaces the original only when complete.
Future<bool> writeAudioTags(File file, AudioTags tags) async {
  final temp = File('${file.path}.vyrotag');
  RandomAccessFile? input;
  try {
    input = await file.open();
    final head = await input.read(12);
    final container = _sniff(head);
    if (container == _Container.other) return false;

    final length = await input.length();
    final sink = temp.openWrite();
    try {
      final ok = container == _Container.mp3
          ? await _writeMp3(input, length, sink, tags)
          : await _writeMp4(input, length, sink, tags);
      if (!ok) return false;
      await sink.flush();
    } finally {
      await sink.close();
    }
    await input.close();
    input = null;
    await temp.rename(file.path);
    return true;
  } catch (_) {
    return false;
  } finally {
    try {
      await input?.close();
    } catch (_) {}
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
  }
}

/// Reads the tags of [file], or null when there are none it understands.
Future<AudioTags?> readAudioTags(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final container = _sniff(await input.read(12));
    if (container == _Container.other) return null;
    final length = await input.length();
    return container == _Container.mp3
        ? await _readId3(input)
        : await _readMp4(input, length);
  } catch (_) {
    return null;
  } finally {
    try {
      await input?.close();
    } catch (_) {}
  }
}

Future<void> _copyRange(
  RandomAccessFile input,
  IOSink sink,
  int start,
  int end,
) async {
  await input.setPosition(start);
  var left = end - start;
  while (left > 0) {
    final chunk = await input.read(left < 262144 ? left : 262144);
    if (chunk.isEmpty) throw const FileSystemException('Archivo truncado');
    sink.add(chunk);
    left -= chunk.length;
    // Keeps memory flat on long files.
    await sink.flush();
  }
}

Uint8List _u32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

int _readU32(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes, at, at + 4).getUint32(0);

bool _isPng(Uint8List data) =>
    data.length > 4 && data[0] == 0x89 && data[1] == 0x50;

// ─── MP3 (ID3v2) ─────────────────────────────────────────────────────────────

int _syncsafe(Uint8List b, int at) =>
    ((b[at] & 0x7F) << 21) |
    ((b[at + 1] & 0x7F) << 14) |
    ((b[at + 2] & 0x7F) << 7) |
    (b[at + 3] & 0x7F);

/// Size in bytes of the ID3v2 tag at the start of the file (0 if none).
Future<int> _id3Length(RandomAccessFile input) async {
  await input.setPosition(0);
  final head = await input.read(10);
  if (head.length < 10 || latin1.decode(head.sublist(0, 3)) != 'ID3') return 0;
  final footer = (head[5] & 0x10) != 0 ? 10 : 0;
  return 10 + _syncsafe(head, 6) + footer;
}

Uint8List _frame(String id, List<int> body) =>
    (BytesBuilder()
          ..add(latin1.encode(id))
          ..add(_u32(body.length))
          ..add(const [0, 0])
          ..add(body))
        .toBytes();

Uint8List _textFrame(String id, String text) {
  // Encoding 1: UTF-16 with byte order mark (ID3v2.3 has no UTF-8).
  final body = <int>[1, 0xFF, 0xFE];
  for (final unit in text.codeUnits) {
    body
      ..add(unit & 0xFF)
      ..add(unit >> 8);
  }
  return _frame(id, body);
}

Future<bool> _writeMp3(
  RandomAccessFile input,
  int length,
  IOSink sink,
  AudioTags tags,
) async {
  final skip = await _id3Length(input);
  if (skip >= length) return false;
  final frames = BytesBuilder();
  if (tags.title != null) frames.add(_textFrame('TIT2', tags.title!));
  if (tags.artist != null) frames.add(_textFrame('TPE1', tags.artist!));
  if (tags.album != null) frames.add(_textFrame('TALB', tags.album!));
  final cover = tags.cover;
  if (cover != null) {
    frames.add(
      _frame('APIC', [
        0,
        ...latin1.encode(_isPng(cover) ? 'image/png' : 'image/jpeg'),
        0,
        3, // front cover
        0, // empty description
        ...cover,
      ]),
    );
  }
  final size = frames.length;
  sink.add([
    ...latin1.encode('ID3'),
    3,
    0,
    0,
    (size >> 21) & 0x7F,
    (size >> 14) & 0x7F,
    (size >> 7) & 0x7F,
    size & 0x7F,
  ]);
  sink.add(frames.toBytes());
  await _copyRange(input, sink, skip, length);
  return true;
}

String? _decodeText(Uint8List body) {
  if (body.isEmpty) return null;
  final encoding = body[0];
  var data = body.sublist(1);
  String text;
  if (encoding == 1 || encoding == 2) {
    var little = false;
    if (encoding == 1 && data.length >= 2) {
      little = data[0] == 0xFF;
      data = data.sublist(2);
    }
    text = String.fromCharCodes([
      for (var i = 0; i + 1 < data.length; i += 2)
        little ? data[i] | (data[i + 1] << 8) : (data[i] << 8) | data[i + 1],
    ]);
  } else if (encoding == 3) {
    text = utf8.decode(data, allowMalformed: true);
  } else {
    text = latin1.decode(data);
  }
  final clean = text.replaceAll('\u0000', '').trim();
  return clean.isEmpty ? null : clean;
}

Uint8List? _decodePicture(Uint8List body) {
  if (body.length < 4) return null;
  final encoding = body[0];
  var at = body.indexOf(0, 1); // end of the MIME type
  if (at < 0) return null;
  at += 2; // terminator + picture type
  if (encoding == 1 || encoding == 2) {
    while (at + 1 < body.length && (body[at] != 0 || body[at + 1] != 0)) {
      at += 2;
    }
    at += 2;
  } else {
    while (at < body.length && body[at] != 0) {
      at++;
    }
    at++;
  }
  return at < body.length ? body.sublist(at) : null;
}

Future<AudioTags?> _readId3(RandomAccessFile input) async {
  final total = await _id3Length(input);
  if (total <= 10 || total > _maxMoovBytes) return null;
  await input.setPosition(0);
  final tag = await input.read(total);
  final version = tag[3];
  if (version != 3 && version != 4) return null;
  String? title, artist, album;
  Uint8List? cover;
  var at = 10;
  while (at + 10 <= tag.length && tag[at] != 0) {
    final id = latin1.decode(tag.sublist(at, at + 4));
    final size = version == 4 ? _syncsafe(tag, at + 4) : _readU32(tag, at + 4);
    final end = at + 10 + size;
    if (size < 0 || end > tag.length) break;
    final body = tag.sublist(at + 10, end);
    switch (id) {
      case 'TIT2':
        title = _decodeText(body);
      case 'TPE1':
        artist = _decodeText(body);
      case 'TALB':
        album = _decodeText(body);
      case 'APIC':
        cover ??= _decodePicture(body);
    }
    at = end;
  }
  return AudioTags(title: title, artist: artist, album: album, cover: cover);
}

// ─── MP4 / M4A ───────────────────────────────────────────────────────────────

class _Box {
  final String type;
  final int start;
  final int end;
  final int headerSize;
  const _Box(this.type, this.start, this.end, this.headerSize);
}

/// The boxes laid out back to back in [bytes] from [from] to [to].
List<_Box> _boxes(Uint8List bytes, int from, int to) {
  final out = <_Box>[];
  var at = from;
  while (at + 8 <= to) {
    var size = _readU32(bytes, at);
    var header = 8;
    if (size == 1) {
      if (at + 16 > to) break;
      size = ByteData.sublistView(bytes, at + 8, at + 16).getUint64(0);
      header = 16;
    } else if (size == 0) {
      size = to - at;
    }
    if (size < header || at + size > to) break;
    final type = latin1.decode(bytes.sublist(at + 4, at + 8));
    out.add(_Box(type, at, at + size, header));
    at += size;
  }
  return out;
}

Future<List<_Box>> _fileBoxes(RandomAccessFile input, int length) async {
  final out = <_Box>[];
  var at = 0;
  while (at + 8 <= length) {
    await input.setPosition(at);
    final head = await input.read(16);
    var size = _readU32(head, 0);
    var header = 8;
    if (size == 1 && head.length >= 16) {
      size = ByteData.sublistView(head, 8, 16).getUint64(0);
      header = 16;
    } else if (size == 0) {
      size = length - at;
    }
    if (size < header || at + size > length) break;
    out.add(_Box(latin1.decode(head.sublist(4, 8)), at, at + size, header));
    at += size;
  }
  return out;
}

Uint8List _box(String type, List<int> body) =>
    (BytesBuilder()
          ..add(_u32(8 + body.length))
          ..add(latin1.encode(type))
          ..add(body))
        .toBytes();

Uint8List _item(String type, int dataType, List<int> value) =>
    _box(type, _box('data', [..._u32(dataType), ..._u32(0), ...value]));

Uint8List _meta(AudioTags tags) {
  final cover = tags.cover;
  final ilst = <int>[
    if (tags.title != null) ..._item('©nam', 1, utf8.encode(tags.title!)),
    if (tags.artist != null) ..._item('©ART', 1, utf8.encode(tags.artist!)),
    if (tags.album != null) ..._item('©alb', 1, utf8.encode(tags.album!)),
    if (cover != null) ..._item('covr', _isPng(cover) ? 14 : 13, cover),
  ];
  final handler = _box('hdlr', [
    ..._u32(0),
    ..._u32(0),
    ...latin1.encode('mdir'),
    ...latin1.encode('appl'),
    ...List<int>.filled(9, 0),
  ]);
  return _box('meta', [..._u32(0), ...handler, ..._box('ilst', ilst)]);
}

/// Moves every chunk offset at or past [from] by [delta].
void _shiftOffsets(Uint8List moov, int start, int end, int from, int delta) {
  for (final box in _boxes(moov, start, end)) {
    final body = box.start + box.headerSize;
    switch (box.type) {
      case 'trak' || 'mdia' || 'minf' || 'stbl':
        _shiftOffsets(moov, body, box.end, from, delta);
      case 'stco' || 'co64':
        final wide = box.type == 'co64';
        final data = ByteData.sublistView(moov);
        final count = data.getUint32(body + 4);
        for (var i = 0; i < count; i++) {
          final at = body + 8 + i * (wide ? 8 : 4);
          final value = wide ? data.getUint64(at) : data.getUint32(at);
          if (value < from) continue;
          if (wide) {
            data.setUint64(at, value + delta);
          } else {
            data.setUint32(at, value + delta);
          }
        }
    }
  }
}

Future<bool> _writeMp4(
  RandomAccessFile input,
  int length,
  IOSink sink,
  AudioTags tags,
) async {
  final top = await _fileBoxes(input, length);
  // Fragmented files index their audio differently: leave them as they are.
  if (top.any((b) => b.type == 'moof')) return false;
  final moovBox = top.where((b) => b.type == 'moov').firstOrNull;
  if (moovBox == null || moovBox.end - moovBox.start > _maxMoovBytes) {
    return false;
  }
  await input.setPosition(moovBox.start);
  final old = await input.read(moovBox.end - moovBox.start);
  final children = _boxes(old, moovBox.headerSize, old.length);
  if (children.any((b) => b.type == 'mvex')) return false;

  final body = BytesBuilder();
  final userData = BytesBuilder();
  for (final child in children) {
    if (child.type != 'udta') {
      body.add(old.sublist(child.start, child.end));
      continue;
    }
    for (final kept in _boxes(old, child.start + child.headerSize, child.end)) {
      if (kept.type != 'meta') userData.add(old.sublist(kept.start, kept.end));
    }
  }
  userData.add(_meta(tags));
  body.add(_box('udta', userData.toBytes()));
  final moov = _box('moov', body.toBytes());

  _shiftOffsets(moov, 8, moov.length, moovBox.end, moov.length - old.length);

  await _copyRange(input, sink, 0, moovBox.start);
  sink.add(moov);
  await _copyRange(input, sink, moovBox.end, length);
  return true;
}

Future<AudioTags?> _readMp4(RandomAccessFile input, int length) async {
  final top = await _fileBoxes(input, length);
  final moovBox = top.where((b) => b.type == 'moov').firstOrNull;
  if (moovBox == null || moovBox.end - moovBox.start > _maxMoovBytes) {
    return null;
  }
  await input.setPosition(moovBox.start);
  final moov = await input.read(moovBox.end - moovBox.start);

  _Box? child(int from, int to, String type) =>
      _boxes(moov, from, to).where((b) => b.type == type).firstOrNull;

  final udta = child(moovBox.headerSize, moov.length, 'udta');
  if (udta == null) return null;
  final meta = child(udta.start + udta.headerSize, udta.end, 'meta');
  if (meta == null) return null;
  // `meta` carries 4 bytes of version/flags before its children.
  final ilst = child(meta.start + meta.headerSize + 4, meta.end, 'ilst');
  if (ilst == null) return null;

  String? title, artist, album;
  Uint8List? cover;
  for (final item in _boxes(moov, ilst.start + ilst.headerSize, ilst.end)) {
    final data = child(item.start + item.headerSize, item.end, 'data');
    if (data == null || data.end - data.start < 16) continue;
    final value = moov.sublist(data.start + 16, data.end);
    switch (item.type) {
      case '©nam':
        title = utf8.decode(value, allowMalformed: true);
      case '©ART':
        artist = utf8.decode(value, allowMalformed: true);
      case '©alb':
        album = utf8.decode(value, allowMalformed: true);
      case 'covr':
        cover = value;
    }
  }
  return AudioTags(title: title, artist: artist, album: album, cover: cover);
}
