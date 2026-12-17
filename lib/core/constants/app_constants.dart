/// AppConstants — VYRO
class AppConstants {
  static const String appName = 'VYRO';
  static const String appFullName = 'VYRO';
  static const String appTagline = 'FIND IT. SAVE IT. PLAY IT.';
  static const int defaultMaxConcurrentDownloads = 2;
  static const String githubOwner = 'TheWiche';
  static const String githubRepo = 'vyro';
  static const String githubLatestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String githubReleasesListApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases?per_page=100';
  // One small static file (published with the project site) listing the newest
  // build per platform. First choice for update checks: a single request, no
  // GitHub API rate limit, and always the newest even with hundreds of releases.
  static const String updateManifestUrl =
      'https://$githubOwner'
      '.github.io/$githubRepo/latest.json';
  static const String githubReleasesUrl =
      'https://github.com/$githubOwner/$githubRepo/releases';

  // Notification Channel Constants
  static const String downloadChannelId = 'vyro_download_progress_channel';
  static const String downloadChannelName = 'Progreso de descargas';
  static const String downloadChannelDesc =
      'Notificaciones en tiempo real del progreso de descarga';

  static const String completeChannelId = 'vyro_download_complete_channel';
  static const String completeChannelName = 'Descargas completadas';
  static const String completeChannelDesc =
      'Notificaciones cuando una descarga finaliza o falla';

  // Foreground Task
  static const String foregroundNotificationTitle =
      'VYRO ejecutándose en segundo plano';
  static const String foregroundNotificationBody =
      'Gestionando descargas activas';

  // Download folder names
  static const String appDownloadFolderName = 'VYRO';
  static const String legacyDownloadFolderName = 'AuraMedia';
  static const String defaultAudioSubfolder = 'Audio';
  static const String defaultVideoSubfolder = 'Video';

  // SharedPreferences keys
  static const String prefThemeMode = 'pref_theme_mode';
  static const String prefAmoledDark = 'pref_amoled_dark';
  static const String prefAudioPlayerPackage = 'pref_audio_player_package';
  static const String prefAudioPlayerName = 'pref_audio_player_name';
  static const String prefVideoPlayerPackage = 'pref_video_player_package';
  static const String prefVideoPlayerName = 'pref_video_player_name';

  static const String prefDefaultQuality = 'pref_default_quality';
  static const String prefDefaultVideoFormat = 'pref_default_video_format';
  static const String prefDefaultMediaType = 'pref_default_media_type';
  static const String prefAudioDownloadPath = 'pref_audio_download_path';
  static const String prefVideoDownloadPath = 'pref_video_download_path';
  static const String prefShareBehavior = 'pref_share_behavior';
  static const String prefAutoCloseShareModal = 'pref_auto_close_share_modal';
  static const String prefAudioFormat = 'pref_audio_format';
  static const String prefDuplicatePolicy = 'pref_duplicate_policy';
  static const String prefIncludeAuthorInFilename =
      'pref_include_author_in_filename';
  static const String prefScanMediaLibrary = 'pref_scan_media_library';
  static const String prefWifiOnly = 'pref_wifi_only';
  static const String prefMaxConcurrentDownloads =
      'pref_max_concurrent_downloads';
  static const String prefSaveDownloadHistory = 'pref_save_download_history';

  // Task persistence & IPC keys (kept backward-compatible so existing history survives upgrade)
  static const String prefTasksHistory = 'aura_download_tasks_v1';
  static const String prefPendingEnqueueTasks = 'aura_pending_enqueue_tasks_v1';
  static const String prefPendingMainOpenUrl = 'aura_pending_main_open_url';

  // Internal music player & Equalizer prefs
  static const String prefFavoriteTrackPaths = 'pref_vyro_favorite_tracks_v1';
  static const String prefRecentTrackPaths = 'pref_vyro_recent_tracks_v1';
  static const String prefEqEnabled = 'pref_vyro_eq_enabled_v1';
  static const String prefEqPreset = 'pref_vyro_eq_preset_v1';
  static const String prefEqBands = 'pref_vyro_eq_bands_v1';
  static const String prefEqBassBoost = 'pref_vyro_eq_bass_v1';
  static const String prefEqVirtualizer = 'pref_vyro_eq_virtualizer_v1';
  static const String prefEqLoudness = 'pref_vyro_eq_loudness_v1';
  static const String prefPlaybackSpeed = 'pref_vyro_playback_speed_v1';
  static const String prefMusicCacheLimitMb =
      'pref_vyro_music_cache_limit_mb_v1';
  // Master cache switch (absent = device default: off on TV, on elsewhere).
  static const String prefCacheEnabled = 'pref_vyro_cache_enabled_v1';
  // Transition between songs: 0 = gapless only, else 3/6/9/12 s fade.
  static const String prefCrossfadeSeconds = 'pref_vyro_crossfade_seconds_v1';
  // Skip long dead air between songs (default ON).
  static const String prefSkipSilence = 'pref_vyro_skip_silence_v1';
  static const String prefNormalizeVolume = 'pref_vyro_normalize_volume_v1';
  static const String prefTvMargin = 'pref_vyro_tv_margin_v1';
  // Desktop: ask before the window closes (default ON).
  static const String prefConfirmClose = 'pref_vyro_confirm_close_v1';
  static const String prefStreamingQuality = 'pref_vyro_streaming_quality_v1';
  static const String prefCachedYtMusicTracks =
      'pref_vyro_cached_yt_music_tracks_v1';
  static const String prefLocalPlaylists = 'pref_vyro_local_playlists_v1';
  static const String prefAutoRadioSimilar = 'pref_vyro_auto_radio_similar_v1';

  /// "Reproducción automática" (same key as the legacy auto-radio flag so
  /// existing installs keep their choice).
  static const String prefAutoplayEnabled = prefAutoRadioSimilar;

  /// Per-artist taste scores learned from skips / listens / favourites.
  static const String prefRadioTaste = 'pref_vyro_radio_taste_v1';

  // Music recognition (Shazam) keys
  static const String prefShazamProvider = 'pref_shazam_provider';
  static const String prefShazamRapidApiKey = 'pref_shazam_rapidapi_key';
  static const String prefShazamProxyUrl = 'pref_shazam_proxy_url';
  static const String prefRecognitionUsageMonth =
      'pref_recognition_usage_month';
  static const String prefRecognitionUsageCount =
      'pref_recognition_usage_count';
  static const String prefRecognitionHistory = 'pref_recognition_history_v1';

  // App updates (GitHub Releases)
  static const String prefAutoCheckUpdates = 'pref_auto_check_updates_v1';
  static const String prefSkippedUpdateVersion =
      'pref_skipped_update_version_v1';
}
