/// Turns the markdown body of a GitHub release into structured sections so the
/// update dialog can render readable, scannable notes instead of raw markdown.
///
/// Recommended release-notes format (see RELEASING.md):
///
/// ```
/// Short summary sentence.
///
/// ## Novedades
/// - Something new
/// ## Mejoras
/// - Something better
/// ## Correcciones
/// - Something fixed
/// ```
///
/// Notes written without headings still work: bullets are grouped by
/// conventional prefixes such as `feat:` / `fix:`.
library;

enum VyroNoteKind { added, improved, fixed, other }

class VyroNoteSection {
  final VyroNoteKind kind;
  final String title;
  final List<String> items;

  const VyroNoteSection({
    required this.kind,
    required this.title,
    required this.items,
  });
}

class VyroParsedNotes {
  /// First free-text paragraph (before any section), if any.
  final String summary;
  final List<VyroNoteSection> sections;

  const VyroParsedNotes({this.summary = '', this.sections = const []});

  bool get isEmpty => summary.isEmpty && sections.isEmpty;
}

class VyroReleaseNotesParser {
  VyroReleaseNotesParser._();

  static final RegExp _heading = RegExp(r'^#{1,6}\s*(.+?)\s*#*$');
  static final RegExp _boldHeading = RegExp(r'^\*\*(.{2,40}?)\*\*:?$');
  static final RegExp _colonHeading = RegExp(r'^([^\-*•+|].{1,34}):$');
  static final RegExp _bullet = RegExp(r'^[-*•+]\s+(.+)$');
  static final RegExp _numbered = RegExp(r'^\d+[.)]\s+(.+)$');
  static final RegExp _rule = RegExp(r'^([-*_])\1{2,}$');
  static final RegExp _conventional = RegExp(
    r'^(feat|fix|perf|refactor|chore|docs|style|ui|build|ci|test)(\([^)]*\))?!?:\s*',
    caseSensitive: false,
  );
  static final RegExp _skipHeading = RegExp(
    r'descarg|download|assets|archivos|instal|checksum|sha-?256|requisitos',
    caseSensitive: false,
  );
  static final RegExp _versionHeading = RegExp(
    r'^(vyro\b|v?\d+\.\d+)',
    caseSensitive: false,
  );

  static VyroParsedNotes parse(String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');

    final summaryParts = <String>[];
    var summaryClosed = false;

    final sections = <VyroNoteSection>[];
    // Mutable working section.
    VyroNoteKind? curKind;
    String curTitle = '';
    var curItems = <String>[];
    var skipping = false;
    var introBullets = <String>[];

    void flush() {
      if (curKind != null && curItems.isNotEmpty) {
        sections.add(
          VyroNoteSection(kind: curKind!, title: curTitle, items: curItems),
        );
      }
      curKind = null;
      curTitle = '';
      curItems = <String>[];
    }

    void startSection(String rawTitle) {
      flush();
      final title = _clean(rawTitle).replaceAll(RegExp(r':$'), '').trim();
      skipping = _skipHeading.hasMatch(title);
      if (skipping) return;
      if (_versionHeading.hasMatch(title)) {
        // "VYRO v3.6.0" style titles are not content sections.
        return;
      }
      curKind = _classify(title);
      curTitle = _defaultTitle(curKind!, title);
    }

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) {
        if (summaryParts.isNotEmpty) summaryClosed = true;
        continue;
      }
      if (_rule.hasMatch(line)) continue;
      if (line.startsWith('|')) continue; // markdown tables (asset lists)
      if (line.toLowerCase().contains('full changelog')) continue;

      final headingMatch = _heading.firstMatch(line);
      if (headingMatch != null) {
        startSection(headingMatch.group(1)!);
        summaryClosed = true;
        continue;
      }

      final bulletMatch =
          _bullet.firstMatch(line) ?? _numbered.firstMatch(line);
      if (bulletMatch == null) {
        final boldMatch = _boldHeading.firstMatch(line);
        final colonMatch = _colonHeading.firstMatch(line);
        if (boldMatch != null || colonMatch != null) {
          startSection((boldMatch ?? colonMatch)!.group(1)!);
          summaryClosed = true;
          continue;
        }
      }

      if (skipping) continue;

      if (bulletMatch != null) {
        final text = _clean(
          bulletMatch.group(1)!,
          stripPrefix: curKind != null,
        );
        if (text.isEmpty) continue;
        if (curKind == null) {
          introBullets.add(text);
        } else {
          curItems.add(text);
        }
        continue;
      }

      // Plain text line.
      final text = _clean(line);
      if (text.isEmpty) continue;
      if (curKind == null && introBullets.isEmpty && !summaryClosed) {
        summaryParts.add(text);
      } else if (curKind != null && curItems.isNotEmpty) {
        // Continuation of the previous bullet (wrapped line).
        curItems[curItems.length - 1] = '${curItems.last} $text';
      } else if (curKind != null) {
        curItems.add(text);
      } else if (introBullets.isNotEmpty) {
        introBullets[introBullets.length - 1] = '${introBullets.last} $text';
      }
    }
    flush();

    if (introBullets.isNotEmpty) {
      final grouped = <VyroNoteKind, List<String>>{};
      for (final b in introBullets) {
        final kind = _classifyBullet(b);
        grouped
            .putIfAbsent(kind, () => <String>[])
            .add(b.replaceFirst(_conventional, '').trim());
      }
      for (final kind in VyroNoteKind.values) {
        final items = grouped[kind];
        if (items == null) continue;
        sections.add(
          VyroNoteSection(
            kind: kind,
            title: _defaultTitle(kind, ''),
            items: items.map(_capitalize).toList(),
          ),
        );
      }
    }

    // Merge sections that share kind + title, keep a stable reading order.
    final merged = <String, VyroNoteSection>{};
    for (final s in sections) {
      final key = '${s.kind.index}|${s.title}';
      final existing = merged[key];
      merged[key] = existing == null
          ? s
          : VyroNoteSection(
              kind: s.kind,
              title: s.title,
              items: [...existing.items, ...s.items],
            );
    }
    final ordered = merged.values.toList()
      ..sort((a, b) => a.kind.index.compareTo(b.kind.index));

    var summary = summaryParts.join(' ').trim();
    if (summary.length > 240) {
      summary = '${summary.substring(0, 237).trimRight()}…';
    }
    return VyroParsedNotes(summary: summary, sections: ordered);
  }

  static VyroNoteKind _classify(String title) {
    final t = title.toLowerCase();
    if (RegExp(r'nuev|new|a[ñn]ad|agreg|feature|novedad|added').hasMatch(t)) {
      return VyroNoteKind.added;
    }
    if (RegExp(
      r'mejor|improv|cambio|change|optimiz|rendimiento|perf',
    ).hasMatch(t)) {
      return VyroNoteKind.improved;
    }
    if (RegExp(r'correc|fix|error|bug|arregl|soluc').hasMatch(t)) {
      return VyroNoteKind.fixed;
    }
    return VyroNoteKind.other;
  }

  static VyroNoteKind _classifyBullet(String text) {
    final t = text.toLowerCase();
    if (RegExp(r'^(feat|nuevo|nueva|a[ñn]ad|agreg)').hasMatch(t)) {
      return VyroNoteKind.added;
    }
    if (RegExp(r'^(fix|corrig|arregl|solucion)').hasMatch(t)) {
      return VyroNoteKind.fixed;
    }
    if (RegExp(r'^(perf|refactor|ui|style|mejor|optimiz|cambi)').hasMatch(t)) {
      return VyroNoteKind.improved;
    }
    return VyroNoteKind.other;
  }

  static String _defaultTitle(VyroNoteKind kind, String given) {
    switch (kind) {
      case VyroNoteKind.added:
        return 'Novedades';
      case VyroNoteKind.improved:
        return 'Mejoras';
      case VyroNoteKind.fixed:
        return 'Correcciones';
      case VyroNoteKind.other:
        return given.isEmpty ? 'Otros cambios' : _capitalize(given);
    }
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  /// Strips inline markdown (bold, code, links, bare URLs, leading emoji).
  static String _clean(String input, {bool stripPrefix = true}) {
    var s = input;
    s = s.replaceAllMapped(
      RegExp(r'!?\[([^\]]*)\]\([^)]*\)'),
      (m) => m.group(1) ?? '',
    );
    s = s.replaceAll(RegExp(r'https?://\S+'), '');
    s = s.replaceAll(RegExp(r'(\*\*|__|`|~~)'), '');
    s = s.replaceAll(RegExp(r'(?<![\w*])\*(?!\s)|(?<!\s)\*(?![\w*])'), '');
    s = s.replaceFirst(
      RegExp(
        r'^[\u{1F000}-\u{1FFFF}\u{2600}-\u{27BF}\u{FE0F}\s]+',
        unicode: true,
      ),
      '',
    );
    if (stripPrefix) s = s.replaceFirst(_conventional, '');
    s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return s;
  }
}
