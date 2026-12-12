import 'package:flutter/widgets.dart';
import 'settings_text_fold.dart';

/// Implemented by the standard row widgets so a [SettingsEntry] can take its
/// searchable title/subtitle straight from the widget that is displayed.
abstract interface class SettingsSearchable {
  String get title;
  String get subtitle;
}

/// One searchable settings row. The [child] is the REAL row widget, so the
/// normal list and the search results render exactly the same thing and the
/// index cannot drift from what the user sees.
@immutable
class SettingsEntry {
  /// Stable unique id, e.g. `downloads.video_quality`.
  final String id;
  final String title;
  final String subtitle;

  /// Hidden synonyms (space separated, any language/accents) that find this row.
  final String keywords;
  final Widget child;

  const SettingsEntry({
    required this.id,
    required this.title,
    required this.child,
    this.subtitle = '',
    this.keywords = '',
  });

  /// Entry whose title/subtitle come from the displayed [row] widget itself
  /// (switch, dropdown or folder tile), so text can never diverge.
  factory SettingsEntry.row({
    required String id,
    required SettingsSearchable row,
    String keywords = '',
  }) {
    assert(row is Widget, 'row must be a Widget');
    return SettingsEntry(
      id: id,
      title: row.title,
      subtitle: row.subtitle,
      keywords: keywords,
      child: row as Widget,
    );
  }
}

/// A titled group of [SettingsEntry]s (one card in the normal list).
@immutable
class SettingsSectionData {
  final String id;
  final String label;
  final List<SettingsEntry> entries;

  const SettingsSectionData({
    required this.id,
    required this.label,
    required this.entries,
  });

  SettingsSectionData withEntries(List<SettingsEntry> next) =>
      SettingsSectionData(id: id, label: label, entries: next);
}

/// Pure filtering over [SettingsSectionData]; no widgets involved.
class SettingsSearchIndex {
  const SettingsSearchIndex._();

  /// Folded text a query is matched against: section label, title, subtitle
  /// and hidden keywords.
  static String haystack(SettingsSectionData section, SettingsEntry entry) =>
      foldSettingsText(
        '${section.label} ${entry.title} ${entry.subtitle} ${entry.keywords}',
      );

  static bool matches(
    SettingsSectionData section,
    SettingsEntry entry,
    String query,
  ) {
    final tokens = foldSettingsTokens(query);
    if (tokens.isEmpty) return true;
    final text = haystack(section, entry);
    return tokens.every(text.contains);
  }

  /// Sections reduced to the matching rows; sections without matches are
  /// dropped. An empty/blank query returns [sections] untouched.
  static List<SettingsSectionData> filter(
    List<SettingsSectionData> sections,
    String query,
  ) {
    if (foldSettingsTokens(query).isEmpty) return sections;
    final result = <SettingsSectionData>[];
    for (final section in sections) {
      final hits = [
        for (final e in section.entries)
          if (matches(section, e, query)) e,
      ];
      if (hits.isNotEmpty) result.add(section.withEntries(hits));
    }
    return result;
  }
}
