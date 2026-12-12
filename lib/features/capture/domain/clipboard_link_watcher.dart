import 'dart:io';

import 'package:flutter/services.dart';

import '../../../core/services/share_intent_service.dart';
import '../../downloader/data/datasources/spotify_extractor.dart';
import '../../downloader/data/datasources/youtube_extractor.dart';
import '../data/handled_link_store.dart';

/// Reads the plain-text clipboard. Must never throw.
typedef ClipboardTextReader = Future<String?> Function();

Future<String?> _readSystemClipboard() async {
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  } catch (_) {
    // Android 10+ denies clipboard reads while not focused; desktop may be busy.
    return null;
  }
}

/// Pure helpers that turn arbitrary text / files into a single link.
class LinkTextParser {
  LinkTextParser._();

  /// Clipboards can hold megabytes; only the head is ever inspected.
  static const int maxInspectedChars = 4096;

  static final RegExp _urlRegex = RegExp(
    r'https?:\/\/[^\s<>"]+',
    caseSensitive: false,
  );

  /// First http(s) link found inside [text] (which may contain extra words),
  /// or null. YouTube links are canonicalised like the share-intent flow does.
  static String? extractAnyUrl(String? text) {
    if (text == null) return null;
    var head = text.trim();
    if (head.isEmpty) return null;
    if (head.length > maxInspectedChars) {
      head = head.substring(0, maxInspectedChars);
    }
    final shared = ShareIntentService.extractUrlFromText(head);
    final candidate = _stripTrailingPunctuation(
      shared ?? _urlRegex.firstMatch(head)?.group(0) ?? '',
    );
    if (candidate.isEmpty) return null;
    final uri = Uri.tryParse(candidate);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return candidate;
  }

  /// Like [extractAnyUrl] but only for links VYRO can really save (YouTube /
  /// YouTube Music / Spotify). Used by the passive clipboard chip so copying a
  /// random web page never prompts.
  static String? extractMediaUrl(String? text) {
    final url = extractAnyUrl(text);
    if (url == null) return null;
    if (YoutubeExtractor.isYoutubeUrl(url) ||
        SpotifyExtractor.isSpotifyUrl(url)) {
      return url;
    }
    return null;
  }

  /// Parses a Windows Internet Shortcut (`.url`) file body and returns the
  /// `URL=` value when it is an http(s) link.
  static String? parseInternetShortcut(String contents) {
    final body = contents.replaceFirst('﻿', '');
    for (final line in body.split(RegExp(r'\r\n|\r|\n'))) {
      final trimmed = line.trim();
      if (trimmed.length < 4) continue;
      if (trimmed.substring(0, 4).toUpperCase() != 'URL=') continue;
      return extractAnyUrl(trimmed.substring(4));
    }
    return null;
  }

  /// Short, human label such as `youtube.com/watch…`.
  static String displayLabel(String url, {int maxLength = 32}) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return url.length <= maxLength ? url : '${url.substring(0, maxLength)}…';
    }
    final host = uri.host.replaceFirst(
      RegExp(r'^www\.', caseSensitive: false),
      '',
    );
    var path = uri.path == '/' ? '' : uri.path;
    var truncated = uri.hasQuery || uri.hasFragment;
    final room = maxLength - host.length;
    if (path.length > room) {
      path = room > 0 ? path.substring(0, room) : '';
      truncated = true;
    }
    final label = '$host$path${truncated ? '…' : ''}';
    return label;
  }

  static String _stripTrailingPunctuation(String url) {
    var end = url.length;
    while (end > 0 && '.,;:!?)]}\'"'.contains(url[end - 1])) {
      end--;
    }
    return url.substring(0, end);
  }
}

/// Turns dropped files (paths) into a link: `.url` shortcuts and small text
/// files are inspected; anything else is ignored.
class DroppedLinkResolver {
  DroppedLinkResolver._();

  static const int maxFileBytes = 64 * 1024;

  static Future<String?> resolve(
    Iterable<String> paths, {
    Future<String> Function(String path)? readFile,
  }) async {
    final read = readFile ?? _readSmallTextFile;
    for (final path in paths) {
      final lower = path.toLowerCase();
      try {
        if (lower.startsWith('http://') || lower.startsWith('https://')) {
          final url = LinkTextParser.extractAnyUrl(path);
          if (url != null) return url;
        } else if (lower.endsWith('.url')) {
          final url = LinkTextParser.parseInternetShortcut(await read(path));
          if (url != null) return url;
        } else if (lower.endsWith('.txt')) {
          final url = LinkTextParser.extractAnyUrl(await read(path));
          if (url != null) return url;
        }
      } catch (_) {
        // Unreadable file: treat as "no link".
      }
    }
    return null;
  }

  static Future<String> _readSmallTextFile(String path) async {
    final file = File(path);
    if (await file.length() > maxFileBytes) return '';
    final bytes = await file.readAsBytes();
    // .url files are ANSI/UTF-8 in practice; never fail on odd bytes.
    return String.fromCharCodes(
      bytes.length >= 3 &&
              bytes[0] == 0xEF &&
              bytes[1] == 0xBB &&
              bytes[2] == 0xBF
          ? bytes.sublist(3)
          : bytes,
    );
  }
}

/// Decides whether the clipboard holds a NEW, supported link worth offering.
///
/// It reads the clipboard only when [check] is called (app resume, screen
/// shown); there is no polling. A link is offered once: after the user saves or
/// dismisses it (or the chip times out) call [markHandled].
class ClipboardLinkWatcher {
  ClipboardLinkWatcher({
    HandledLinkStore? store,
    ClipboardTextReader? reader,
    this.minInterval = const Duration(milliseconds: 600),
    DateTime Function()? now,
  }) : store = store ?? HandledLinkStore(),
       _reader = reader ?? _readSystemClipboard,
       _now = now ?? DateTime.now;

  final HandledLinkStore store;
  final ClipboardTextReader _reader;
  final Duration minInterval;
  final DateTime Function() _now;

  DateTime? _lastCheck;
  bool _checking = false;

  /// Link currently offered to the user (not handled yet).
  String? current;

  /// Returns a supported link that was not handled before, or null.
  Future<String?> check() async {
    if (_checking) return null;
    final started = _now();
    final last = _lastCheck;
    if (last != null && started.difference(last) < minInterval) return null;
    _checking = true;
    _lastCheck = started;
    try {
      final text = await _reader();
      final url = LinkTextParser.extractMediaUrl(text);
      if (url == null) return null;
      if (url == current) return null;
      if (await store.isHandled(url)) return null;
      current = url;
      return url;
    } catch (_) {
      return null;
    } finally {
      _checking = false;
    }
  }

  /// The user saved, dismissed or ignored [url]: never offer it again.
  Future<void> markHandled(String url) async {
    if (current == url) current = null;
    await store.markHandled(url);
  }
}
