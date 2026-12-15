import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/material_symbols_metadata.dart' as ms_meta;
import 'package:material_symbols_icons/symbols.dart';
import 'package:obtainium/utils/material_symbols_rounded_map.dart';

/// Synthetic first tab label in the icon picker showing the entire library.
const String kAllIconsGroup = 'All';

/// Default rounded Material Symbol shown for folders without a custom icon.
const IconData kDefaultFolderIcon = Symbols.folder_rounded;

/// A built-in Google Material Symbols (rounded fill) icon available for
/// category tags and folders.
class CategoryIconOption {
  const CategoryIconOption({
    required this.id,
    required this.label,
    required this.icon,
    required this.group,
    this.keywords = const <String>[],
    this.popularity = 0,
    this.searchCorpus,
  });

  /// Stable Material Symbols name persisted in settings and backups
  /// (for example, `sports_esports`).
  final String id;

  /// Human-readable display label used for search and accessibility tooltips.
  final String label;

  /// Compile-time constant rounded Material Symbol [IconData] so Flutter's
  /// icon tree-shaker retains only `MaterialSymbolsRounded.ttf` in release APKs.
  final IconData icon;

  /// Official Google Material Symbols category tab name.
  final String group;

  /// Extra terms matched when searching in the icon picker.
  final List<String> keywords;

  /// Popularity score from Google Material Symbols metadata (higher = shown earlier).
  final int popularity;

  /// Optional pre-lowercased search text for fast keystroke filtering.
  final String? searchCorpus;

  bool matchesQuery(String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final List<String> tokens = normalizedQuery
        .split(RegExp(r'\s+'))
        .where((String t) => t.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return true;
    final String corpus = searchCorpus ?? _buildSearchCorpus();
    for (final String token in tokens) {
      if (!corpus.contains(token)) return false;
    }
    return true;
  }

  String _buildSearchCorpus() {
    final StringBuffer buffer = StringBuffer()
      ..write(label.toLowerCase())
      ..write(' ')
      ..write(id.toLowerCase())
      ..write(' ')
      ..write(group.toLowerCase());
    for (final String keyword in keywords) {
      buffer
        ..write(' ')
        ..write(keyword.toLowerCase());
    }
    return buffer.toString();
  }
}

/// Renders a Google Material Symbol icon in its **rounded filled** style.
class CategorySymbolIcon extends StatelessWidget {
  const CategorySymbolIcon({
    super.key,
    required this.icon,
    this.size = 16,
    this.color,
    this.semanticLabel,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: size,
      color: color,
      fill: 1.0,
      weight: 400,
      grade: 0,
      opticalSize: 20,
      semanticLabel: semanticLabel,
    );
  }
}

String _normalizeGroupLabel(String rawCategory) {
  switch (rawCategory) {
    case 'Audio&Video':
      return 'Audio & Video';
    case 'UI actions':
      return 'UI Actions';
    default:
      return rawCategory;
  }
}

String _humanizeIconName(String rawName) {
  final List<String> words = rawName
      .split('_')
      .where((String part) => part.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return rawName;
  return words
      .map(
        (String word) => word.length == 1
            ? word.toUpperCase()
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

List<CategoryIconOption> _buildCatalog() {
  final List<String> rawCategories = ms_meta.categoryMap;
  final List<String> rawTags = ms_meta.tagMap;
  final Map<String, ms_meta.SymbolsMetadata> metadataMap = ms_meta.iconMap;

  final List<CategoryIconOption> options = <CategoryIconOption>[];

  kMaterialSymbolsRoundedIcons.forEach((String id, IconData icon) {
    final ms_meta.SymbolsMetadata? meta = metadataMap[id];
    String group = 'Others';
    if (meta != null && meta.categories.isNotEmpty) {
      final int catIndex = meta.categories.first;
      if (catIndex >= 0 && catIndex < rawCategories.length) {
        group = _normalizeGroupLabel(rawCategories[catIndex]);
      }
    }

    final String displaySource =
        (meta?.originalName != null && meta!.originalName!.isNotEmpty)
        ? meta.originalName!
        : id;
    final String label = _humanizeIconName(displaySource);

    final List<String> keywords = <String>[];
    if (meta?.originalName != null &&
        meta!.originalName!.isNotEmpty &&
        meta.originalName != id) {
      keywords.add(meta.originalName!);
    }
    if (meta != null && meta.tags.isNotEmpty) {
      for (final int tagIndex in meta.tags) {
        if (tagIndex >= 0 && tagIndex < rawTags.length) {
          keywords.add(rawTags[tagIndex]);
        }
      }
    }

    final StringBuffer corpus = StringBuffer()
      ..write(label.toLowerCase())
      ..write(' ')
      ..write(id.toLowerCase())
      ..write(' ')
      ..write(group.toLowerCase());
    for (final String keyword in keywords) {
      corpus
        ..write(' ')
        ..write(keyword.toLowerCase());
    }

    options.add(
      CategoryIconOption(
        id: id,
        label: label,
        icon: icon,
        group: group,
        keywords: List<String>.unmodifiable(keywords),
        popularity: meta?.popularity ?? 0,
        searchCorpus: corpus.toString(),
      ),
    );
  });

  // Sort by popularity descending (matching fonts.google.com/icons) with
  // deterministic alphabetical tie-breaking.
  options.sort((CategoryIconOption a, CategoryIconOption b) {
    final int popCmp = b.popularity.compareTo(a.popularity);
    if (popCmp != 0) return popCmp;
    return a.id.compareTo(b.id);
  });

  return List<CategoryIconOption>.unmodifiable(options);
}

List<CategoryIconOption>? _cachedCatalog;
Map<String, CategoryIconOption>? _cachedById;
Map<String, List<CategoryIconOption>>? _cachedByGroup;
List<String>? _cachedGroups;

void _ensureCatalogInitialized() {
  if (_cachedCatalog != null) return;
  final List<CategoryIconOption> catalog = _buildCatalog();
  final Map<String, CategoryIconOption> byId = <String, CategoryIconOption>{};
  final Map<String, List<CategoryIconOption>> byGroup =
      <String, List<CategoryIconOption>>{};

  for (final CategoryIconOption option in catalog) {
    byId[option.id] = option;
    byGroup
        .putIfAbsent(option.group, () => <CategoryIconOption>[])
        .add(option);
  }

  final List<String> sortedGroupNames =
      byGroup.keys.where((String g) => g != 'Others').toList()..sort();
  if (byGroup.containsKey('Others')) {
    sortedGroupNames.add('Others');
  }

  _cachedCatalog = catalog;
  _cachedById = Map<String, CategoryIconOption>.unmodifiable(byId);
  _cachedByGroup = Map<String, List<CategoryIconOption>>.unmodifiable(<
    String,
    List<CategoryIconOption>
  >{
    kAllIconsGroup: catalog,
    for (final String group in sortedGroupNames)
      group: List<CategoryIconOption>.unmodifiable(byGroup[group]!),
  });
  _cachedGroups = List<String>.unmodifiable(<String>[
    kAllIconsGroup,
    ...sortedGroupNames,
  ]);
}

/// Complete built-in library of Google Material Symbols (rounded fill) icons.
List<CategoryIconOption> get kCategoryIconOptions {
  _ensureCatalogInitialized();
  return _cachedCatalog!;
}

/// Ordered tab labels for the icon picker, starting with [kAllIconsGroup]
/// followed by the official Google Material Symbols categories (`Others` last).
List<String> get kCategoryIconGroups {
  _ensureCatalogInitialized();
  return _cachedGroups!;
}

/// Looks up the [CategoryIconOption] for [iconId], or null when unset/unknown.
CategoryIconOption? categoryIconOptionFor(String? iconId) {
  if (iconId == null || iconId.isEmpty) return null;
  if (!kMaterialSymbolsRoundedIcons.containsKey(iconId)) return null;
  _ensureCatalogInitialized();
  return _cachedById![iconId];
}

/// Looks up the rounded Material Symbol [IconData] for [iconId], or null when
/// unset/unknown. O(1) without materializing the full picker metadata catalog.
IconData? categoryIconDataFor(String? iconId) {
  if (iconId == null || iconId.isEmpty) return null;
  return kMaterialSymbolsRoundedIcons[iconId];
}

/// Looks up the rounded Material Symbol [IconData] for a folder's [iconId],
/// falling back to [kDefaultFolderIcon] when unset or unknown.
IconData folderIconDataFor(String? iconId) =>
    categoryIconDataFor(iconId) ?? kDefaultFolderIcon;

/// Filters [kCategoryIconOptions] (or a specific [group] tab) by [query].
List<CategoryIconOption> searchCategoryIcons(
  String query, {
  String group = kAllIconsGroup,
}) {
  _ensureCatalogInitialized();
  final List<CategoryIconOption> source =
      _cachedByGroup![group] ?? const <CategoryIconOption>[];
  final String normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return source;
  return source
      .where((CategoryIconOption option) => option.matchesQuery(normalized))
      .toList(growable: false);
}
