import 'dart:async';
import 'dart:io' show Platform;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import '../../features/downloader/data/datasources/youtube_extractor.dart';

/// ShareIntentService — Intercepts system "Share" intents (e.g. from YouTube or browsers)
/// and triggers automatic parsing in the downloader view.
class ShareIntentService {
  ShareIntentService._();
  static final ShareIntentService instance = ShareIntentService._();

  StreamSubscription<List<SharedMediaFile>>? _intentSub;

  /// Initializes listening for shared links while running and on cold start.
  void initialize({required void Function(String url) onUrlReceived}) {
    // The plugin only has an Android implementation; on Windows it throws
    // MissingPluginException as an unhandled async error.
    if (!Platform.isAndroid) return;

    // 1. Listen for shares while app is in background or foreground
    _intentSub?.cancel();
    _intentSub = ReceiveSharingIntent.instance.getMediaStream().listen(
      (List<SharedMediaFile> value) {
        _handleSharedMedia(value, onUrlReceived);
      },
      onError: (_) {},
    );

    // 2. Handle cold start share intent
    ReceiveSharingIntent.instance.getInitialMedia().then((List<SharedMediaFile> value) {
      if (value.isNotEmpty) {
        _handleSharedMedia(value, onUrlReceived);
        ReceiveSharingIntent.instance.reset();
      }
    });
  }

  void _handleSharedMedia(
    List<SharedMediaFile> files,
    void Function(String url) onUrlReceived,
  ) {
    if (files.isEmpty) return;

    for (final media in files) {
      final rawText = media.path.trim();
      if (rawText.isEmpty) continue;

      final extractedUrl = extractUrlFromText(rawText);
      if (extractedUrl != null && extractedUrl.isNotEmpty) {
        onUrlReceived(extractedUrl);
        ReceiveSharingIntent.instance.reset();
        break;
      }
    }
  }

  /// Extracts the URL or canonical YouTube / Spotify URL from arbitrary shared text,
  /// preserving YouTube `list=` parameters so playlists & mixed links work cleanly.
  static String? extractUrlFromText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final urlRegex = RegExp(r'https?:\/\/[^\s]+', caseSensitive: false);
    final rawUrl = urlRegex.firstMatch(trimmed)?.group(0) ??
        ((trimmed.startsWith('http://') || trimmed.startsWith('https://'))
            ? trimmed
            : null);

    final ytId = YoutubeExtractor.extractVideoId(trimmed);
    final listId = YoutubeExtractor.extractPlaylistId(trimmed);

    if (listId != null && listId.isNotEmpty) {
      if (ytId != null && ytId.length == 11) {
        final isYtMusic = trimmed.toLowerCase().contains('music.youtube.com');
        final host = isYtMusic ? 'music.youtube.com' : 'www.youtube.com';
        return 'https://$host/watch?v=$ytId&list=$listId';
      }
      final isYtMusic = trimmed.toLowerCase().contains('music.youtube.com');
      final host = isYtMusic ? 'music.youtube.com' : 'www.youtube.com';
      return 'https://$host/playlist?list=$listId';
    }

    if (ytId != null && ytId.length == 11) {
      return 'https://www.youtube.com/watch?v=$ytId';
    }

    return rawUrl;
  }

  void dispose() {
    _intentSub?.cancel();
    _intentSub = null;
  }
}

