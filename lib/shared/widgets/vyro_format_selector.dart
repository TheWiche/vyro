import 'package:flutter/material.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_dimensions.dart';
import '../../core/theme/vyro_typography.dart';
import '../../core/utils/formatters.dart';
import '../../features/downloader/data/models/download_task.dart';
import '../../features/downloader/data/models/media_metadata.dart';
import 'vyro_format_selector/vyro_format_selector_parts.dart';

class VyroFormatSelector extends StatelessWidget {
  final MediaType selectedMediaType;
  final VideoQuality selectedQuality;
  final ValueChanged<MediaType> onMediaTypeChanged;
  final ValueChanged<VideoQuality> onQualityChanged;
  final List<VideoQuality> availableQualities;
  final int? audioSizeBytes;
  final int? videoSizeBytes;
  final String audioExtensionLabel;
  final bool compact;

  final List<VideoStreamOption> videoOptions;
  final VideoStreamOption? selectedVideoOption;
  final ValueChanged<VideoStreamOption>? onVideoOptionChanged;
  final List<AudioStreamOption> audioOptions;
  final AudioStreamOption? selectedAudioOption;
  final ValueChanged<AudioStreamOption>? onAudioOptionChanged;
  final AudioFileFormat? selectedAudioFormat;
  final ValueChanged<AudioFileFormat>? onAudioFormatChanged;
  final bool isResolvingFormats;

  const VyroFormatSelector({
    super.key,
    required this.selectedMediaType,
    required this.selectedQuality,
    required this.onMediaTypeChanged,
    required this.onQualityChanged,
    this.availableQualities = const [
      VideoQuality.best,
      VideoQuality.p1080,
      VideoQuality.p720,
      VideoQuality.p480,
      VideoQuality.p360,
    ],
    this.audioSizeBytes,
    this.videoSizeBytes,
    this.audioExtensionLabel = 'MP3',
    this.compact = false,
    this.videoOptions = const [],
    this.selectedVideoOption,
    this.onVideoOptionChanged,
    this.audioOptions = const [],
    this.selectedAudioOption,
    this.onAudioOptionChanged,
    this.selectedAudioFormat,
    this.onAudioFormatChanged,
    this.isResolvingFormats = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final effectiveQuality = availableQualities.contains(selectedQuality)
        ? selectedQuality
        : availableQualities.first;

    final activeAudioExt =
        selectedAudioOption?.extension.toUpperCase() ??
        selectedAudioFormat?.shortLabel ??
        audioExtensionLabel;

    final audioSubtitle = selectedAudioOption != null
        ? '$activeAudioExt · ${selectedAudioOption!.bitrateKbps} kbps · ${Formatters.formatBytes(selectedAudioOption!.sizeBytes)}'
        : (audioSizeBytes != null
              ? '$activeAudioExt · ${Formatters.formatBytes(audioSizeBytes!)}'
              : '$activeAudioExt · Alta calidad');

    final videoSubtitle = selectedVideoOption != null
        ? '${selectedVideoOption!.container.toUpperCase()} · ${selectedVideoOption!.videoCodec} · ${Formatters.formatBytes(selectedVideoOption!.totalSizeBytes)}'
        : (videoSizeBytes != null
              ? 'MP4 · ${Formatters.formatBytes(videoSizeBytes!)}'
              : 'MP4 · ${effectiveQuality.shortLabel}');

    final matchingVideoOpts = _matchingVideoOptions(effectiveQuality);
    final activeAudioFormat =
        selectedAudioFormat ?? SettingsService.instance.getAudioFormat();
    final matchingAudioOpts = audioOptions
        .where((o) => o.format == activeAudioFormat)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Formato',
              style: VyroTypography.label.copyWith(color: tokens.textPrimary),
            ),
            if (isResolvingFormats) ...[
              const SizedBox(width: VyroDimensions.space2),
              SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: tokens.primary,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'Resolviendo...',
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.primary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: VyroDimensions.space2),
        Row(
          children: [
            Expanded(
              child: VyroFormatTile(
                title: 'Solo Audio',
                subtitle: audioSubtitle,
                icon: Icons.music_note_outlined,
                isSelected: selectedMediaType == MediaType.audio,
                compact: compact,
                onTap: () => onMediaTypeChanged(MediaType.audio),
              ),
            ),
            const SizedBox(width: VyroDimensions.space3),
            Expanded(
              child: VyroFormatTile(
                title: 'Video',
                subtitle: videoSubtitle,
                icon: Icons.videocam_outlined,
                isSelected: selectedMediaType == MediaType.video,
                compact: compact,
                onTap: () => onMediaTypeChanged(MediaType.video),
              ),
            ),
          ],
        ),

        if (selectedMediaType == MediaType.audio) ...[
          if (onAudioFormatChanged != null) ...[
            const SizedBox(height: VyroDimensions.space3),
            Text(
              'Formato de audio',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: VyroDimensions.space2),
            Row(
              children: AudioFileFormat.values.map((fmt) {
                final selected = fmt == activeAudioFormat;
                final isLast = fmt == AudioFileFormat.values.last;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: isLast ? 0 : 8),
                    child: VyroFormatPillChip(
                      title: fmt.shortLabel,
                      subtitle: switch (fmt) {
                        AudioFileFormat.mp3 => 'Universal',
                        AudioFileFormat.m4a => 'AAC nativo',
                        AudioFileFormat.webm => 'Opus WebM',
                      },
                      selected: selected,
                      tokens: tokens,
                      onTap: () => onAudioFormatChanged!(fmt),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (matchingAudioOpts.isNotEmpty && onAudioOptionChanged != null) ...[
            const SizedBox(height: VyroDimensions.space2),
            Text(
              'Calidad y bitrate',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: VyroDimensions.space1 + 2),
            if (compact)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: matchingAudioOpts.map((opt) {
                    final isSelected =
                        selectedAudioOption?.id == opt.id ||
                        (selectedAudioOption == null &&
                            opt == matchingAudioOpts.first);
                    final langPart =
                        (opt.trackLanguage != null &&
                            opt.trackLanguage!.isNotEmpty)
                        ? ' · ${opt.trackLanguage}'
                        : '';
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: VyroCompactOptionChip(
                        title:
                            '${opt.qualityTier} · ${opt.bitrateKbps}k$langPart',
                        subtitle:
                            '${opt.codecLabel} · ${Formatters.formatBytes(opt.sizeBytes)}',
                        selected: isSelected,
                        tokens: tokens,
                        onTap: () => onAudioOptionChanged!(opt),
                      ),
                    );
                  }).toList(),
                ),
              )
            else
              ...matchingAudioOpts.map((opt) {
                final isSelected =
                    selectedAudioOption?.id == opt.id ||
                    (selectedAudioOption == null &&
                        opt == matchingAudioOpts.first);
                final langPart =
                    (opt.trackLanguage != null && opt.trackLanguage!.isNotEmpty)
                    ? ' · ${opt.trackLanguage}'
                    : '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: VyroDetailedStreamRow(
                    title:
                        '${opt.qualityTier} · ${opt.bitrateKbps} kbps$langPart',
                    subtitle: '${opt.codecLabel} · ${opt.note}',
                    badge: opt.extension.toUpperCase(),
                    sizeBytes: opt.sizeBytes,
                    selected: isSelected,
                    tokens: tokens,
                    compact: compact,
                    onTap: () => onAudioOptionChanged!(opt),
                  ),
                );
              }),
          ],
        ],

        if (selectedMediaType == MediaType.video) ...[
          const SizedBox(height: VyroDimensions.space3),
          Text(
            'Resolución de video',
            style: VyroTypography.bodySmall.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: VyroDimensions.space2),
          if (compact)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: availableQualities.map((quality) {
                  final selected = quality == effectiveQuality;
                  final hasHighFps =
                      quality != VideoQuality.best &&
                      videoOptions.any(
                        (o) => o.quality == quality && o.fps >= 48,
                      );
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: VyroQualityChip(
                      quality: quality,
                      selected: selected,
                      hasHighFps: hasHighFps,
                      tokens: tokens,
                      onTap: () => onQualityChanged(quality),
                    ),
                  );
                }).toList(),
              ),
            )
          else
            Wrap(
              spacing: VyroDimensions.space2,
              runSpacing: VyroDimensions.space2,
              children: availableQualities.map((quality) {
                final selected = quality == effectiveQuality;
                final hasHighFps =
                    quality != VideoQuality.best &&
                    videoOptions.any(
                      (o) => o.quality == quality && o.fps >= 48,
                    );
                return VyroQualityChip(
                  quality: quality,
                  selected: selected,
                  hasHighFps: hasHighFps,
                  tokens: tokens,
                  onTap: () => onQualityChanged(quality),
                );
              }).toList(),
            ),

          if (matchingVideoOpts.isNotEmpty && onVideoOptionChanged != null) ...[
            const SizedBox(height: VyroDimensions.space2),
            Text(
              'Formato y códec',
              style: VyroTypography.bodySmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: VyroDimensions.space1 + 2),
            if (compact)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: matchingVideoOpts.map((opt) {
                    final isSelected =
                        selectedVideoOption?.id == opt.id ||
                        (selectedVideoOption == null &&
                            opt == matchingVideoOpts.first);
                    final fpsTag = opt.isMuxed ? 'Directo' : '${opt.fps}fps';
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: VyroCompactOptionChip(
                        title:
                            '${opt.container.toUpperCase()} · ${opt.videoCodec} + ${opt.audioCodec}',
                        subtitle:
                            '$fpsTag · ${Formatters.formatBytes(opt.totalSizeBytes)}',
                        selected: isSelected,
                        tokens: tokens,
                        onTap: () => onVideoOptionChanged!(opt),
                      ),
                    );
                  }).toList(),
                ),
              )
            else
              ...matchingVideoOpts.map((opt) {
                final isSelected =
                    selectedVideoOption?.id == opt.id ||
                    (selectedVideoOption == null &&
                        opt == matchingVideoOpts.first);
                final fpsLabel = '${opt.fps}fps';
                final extraTag = opt.isHdr
                    ? '$fpsLabel · HDR'
                    : (opt.isMuxed ? '1 paso · directo' : fpsLabel);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: VyroDetailedStreamRow(
                    title:
                        '${opt.container.toUpperCase()} · ${opt.videoCodec} + ${opt.audioCodec}',
                    subtitle: '$extraTag · ${opt.compatibilityNote}',
                    badge: opt.isMuxed ? 'Rápido' : '${opt.height}p',
                    sizeBytes: opt.totalSizeBytes,
                    selected: isSelected,
                    tokens: tokens,
                    compact: compact,
                    onTap: () => onVideoOptionChanged!(opt),
                  ),
                );
              }),
          ],
        ],
      ],
    );
  }

  List<VideoStreamOption> _matchingVideoOptions(VideoQuality quality) {
    if (videoOptions.isEmpty) return const [];
    if (quality == VideoQuality.best) {
      final topH = videoOptions.first.height;
      return videoOptions.where((o) => o.height == topH).toList();
    }
    final exact = videoOptions.where((o) => o.quality == quality).toList();
    if (exact.isNotEmpty) return exact;
    final targetH = quality.heightPixels;
    if (targetH != null) {
      final lower = videoOptions.where((o) => o.height <= targetH).toList();
      if (lower.isNotEmpty) {
        final h = lower.first.height;
        return lower.where((o) => o.height == h).toList();
      }
    }
    final topH = videoOptions.first.height;
    return videoOptions.where((o) => o.height == topH).toList();
  }
}
