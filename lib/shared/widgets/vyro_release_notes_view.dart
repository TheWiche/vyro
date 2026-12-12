import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/vyro_device.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/release_notes_parser.dart';
import '../../core/theme/vyro_colors.dart';
import '../../core/theme/vyro_typography.dart';
import 'vyro_focus_ring.dart';

const _kMonths = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String _formatDate(DateTime d) {
  final local = d.toLocal();
  return '${local.day} ${_kMonths[local.month - 1]} ${local.year}';
}

/// Readable, scrollable release notes: one block per version, with the
/// changes grouped into Novedades / Mejoras / Correcciones.
///
/// On TV the list takes focus and scrolls with the D-pad (Up/Down); once it
/// reaches either end the key falls through so focus can move to the buttons.
class VyroReleaseNotesView extends StatefulWidget {
  const VyroReleaseNotesView({
    super.key,
    required this.releases,
    this.maxHeight = 340,
  });

  /// Newest first.
  final List<VyroUpdateRelease> releases;
  final double maxHeight;

  @override
  State<VyroReleaseNotesView> createState() => _VyroReleaseNotesViewState();
}

class _VyroReleaseNotesViewState extends State<VyroReleaseNotesView> {
  final ScrollController _scroll = ScrollController();
  bool _focused = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final pos = _scroll.position;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        pos.pixels < pos.maxScrollExtent - 1) {
      _scroll.animateTo(
        math.min(pos.pixels + 140, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
        pos.pixels > 1) {
      _scroll.animateTo(
        math.max(pos.pixels - 140, 0),
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final multiple = widget.releases.length > 1;
    final blocks = <Widget>[];
    for (var i = 0; i < widget.releases.length; i++) {
      final r = widget.releases[i];
      final parsed = VyroReleaseNotesParser.parse(r.notes);
      if (i > 0) blocks.add(const SizedBox(height: 22));
      blocks.add(
        _ReleaseBlock(
          release: r,
          parsed: parsed,
          showHeader: multiple,
          tokens: tokens,
        ),
      );
    }
    if (blocks.isEmpty) return const SizedBox.shrink();

    final content = Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: blocks,
        ),
      ),
    );

    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      decoration: BoxDecoration(
        color: tokens.elevated,
        borderRadius: BorderRadius.circular(18),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: content,
      ),
    );

    if (!VyroDevice.isTv) return box;
    return VyroFocusHighlight(
      focused: _focused,
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: _onKey,
        child: VyroFocusRing(
          focused: _focused,
          radius: 18,
          scale: 1.0,
          reduceMotion: tokens.reduceAnimations,
          child: box,
        ),
      ),
    );
  }
}

class _ReleaseBlock extends StatelessWidget {
  const _ReleaseBlock({
    required this.release,
    required this.parsed,
    required this.showHeader,
    required this.tokens,
  });

  final VyroUpdateRelease release;
  final VyroParsedNotes parsed;
  final bool showHeader;
  final VyroThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];

    if (showHeader) {
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              'v${release.version}',
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (release.publishedAt != null) ...[
              const SizedBox(width: 10),
              Text(
                _formatDate(release.publishedAt!),
                style: VyroTypography.bodySmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ],
          ],
        ),
      );
      children.add(const SizedBox(height: 10));
    }

    if (parsed.isEmpty) {
      children.add(
        Text(
          'Mejoras de estabilidad y rendimiento.',
          style: _body(tokens),
        ),
      );
    } else {
      if (parsed.summary.isNotEmpty) {
        children.add(
          Text(
            parsed.summary,
            style: _body(tokens).copyWith(color: tokens.textPrimary),
          ),
        );
        if (parsed.sections.isNotEmpty) children.add(const SizedBox(height: 16));
      }
      for (var i = 0; i < parsed.sections.length; i++) {
        if (i > 0) children.add(const SizedBox(height: 18));
        children.add(_SectionView(section: parsed.sections[i], tokens: tokens));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  static TextStyle _body(VyroThemeTokens tokens) =>
      VyroTypography.bodyMedium.copyWith(
        color: tokens.textSecondary,
        fontSize: 14,
        height: 1.5,
      );
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section, required this.tokens});

  final VyroNoteSection section;
  final VyroThemeTokens tokens;

  IconData get _icon => switch (section.kind) {
        VyroNoteKind.added => Icons.auto_awesome_rounded,
        VyroNoteKind.improved => Icons.tune_rounded,
        VyroNoteKind.fixed => Icons.build_rounded,
        VyroNoteKind.other => Icons.notes_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final highlight = section.kind == VyroNoteKind.added;
    final accent = highlight ? tokens.primary : tokens.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: highlight ? 0.16 : 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(_icon, size: 14, color: accent),
            ),
            const SizedBox(width: 10),
            Text(
              section.title,
              style: VyroTypography.label.copyWith(
                color: tokens.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final item in section.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 12, left: 8),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    item,
                    style: VyroTypography.bodyMedium.copyWith(
                      color: tokens.textPrimary.withValues(alpha: 0.88),
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
