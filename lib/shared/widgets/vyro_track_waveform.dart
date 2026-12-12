import 'package:flutter/material.dart';

import '../../core/services/waveform_service.dart';
import '../../features/music_player/data/models/vyro_audio_track.dart';
import 'vyro_pulse.dart';

/// True when [track] is a real local audio file whose samples can be decoded
/// (downloaded / library files). Streams and cached `ytm://` entries are not.
bool vyroTrackHasLocalFile(VyroAudioTrack? track) {
  if (track == null) return false;
  final path = track.path.trim();
  if (path.isEmpty || track.isStreamTrack) return false;
  final lower = path.toLowerCase();
  if (lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('ytm://')) {
    return false;
  }
  return true;
}

/// [VyroWaveform] for the current track: draws the real amplitude envelope
/// when the track is a local file, the seeded envelope otherwise (streams,
/// while decoding, or if decoding fails). Decodes only [track] itself.
class VyroTrackWaveform extends StatefulWidget {
  final VyroAudioTrack? track;

  /// Seed used for the fallback envelope. Defaults to the track path.
  final String? seed;
  final double progress;
  final double height;
  final double barWidth;
  final double gap;
  final Color? playedColor;
  final Color? idleColor;
  final bool loading;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  /// Test hook; defaults to [VyroWaveformService.instance].
  final VyroWaveformService? service;

  const VyroTrackWaveform({
    super.key,
    required this.track,
    required this.progress,
    this.seed,
    this.height = 40,
    this.barWidth = 3,
    this.gap = 3,
    this.playedColor,
    this.idleColor,
    this.loading = false,
    this.onChanged,
    this.onChangeEnd,
    this.service,
  });

  @override
  State<VyroTrackWaveform> createState() => _VyroTrackWaveformState();
}

class _VyroTrackWaveformState extends State<VyroTrackWaveform> {
  static const int _buckets = 200;

  List<double>? _peaks;
  String? _requestedPath;

  VyroWaveformService get _service =>
      widget.service ?? VyroWaveformService.instance;

  String? get _localPath =>
      vyroTrackHasLocalFile(widget.track) ? widget.track!.path.trim() : null;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant VyroTrackWaveform old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final path = _localPath;
    if (path == _requestedPath) return;
    _requestedPath = path;
    if (path == null) {
      _peaks = null;
      return;
    }
    _peaks = _service.cachedPeaks(path, buckets: _buckets);
    if (_peaks != null) return;
    _service.peaksFor(path, buckets: _buckets).then((peaks) {
      if (!mounted || _requestedPath != path || peaks == null) return;
      setState(() => _peaks = peaks);
    });
  }

  @override
  Widget build(BuildContext context) {
    return VyroWaveform(
      seed: widget.seed ?? widget.track?.path ?? 'vyro',
      amplitudes: _peaks,
      progress: widget.progress,
      height: widget.height,
      barWidth: widget.barWidth,
      gap: widget.gap,
      playedColor: widget.playedColor,
      idleColor: widget.idleColor,
      loading: widget.loading,
      onChanged: widget.onChanged,
      onChangeEnd: widget.onChangeEnd,
    );
  }
}
