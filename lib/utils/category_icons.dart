import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/material_symbols_metadata.dart' as ms_meta;
import 'package:material_symbols_icons/symbols.dart';
import 'package:obtainium/utils/esde_icons_catalog.dart';
import 'package:obtainium/utils/material_symbols_rounded_map.dart';
import 'package:obtainium/utils/retroactive_icons_catalog.dart';

export 'package:obtainium/utils/esde_icons_catalog.dart'
    show kEsdeCategoryOrder, kEsdeIconPrefix;
export 'package:obtainium/utils/retroactive_icons_catalog.dart'
    show kRetroActiveCategoryOrder, kRetroActiveIconPrefix;

/// Synthetic first tab label in the icon picker showing the entire library.
const String kAllIconsGroup = 'All';

/// Default rounded Material Symbol shown for folders without a custom icon.
const IconData kDefaultFolderIcon = Symbols.folder_rounded;

/// Separator between a Material Symbols icon ID and an optional custom `#RRGGBB`
/// tint color (for example, `sports_esports@#FF5722`).
const String kIconColorSeparator = '@';

/// Attribution metadata for the bundled RetroActive SVG icon library.
const String kRetroActiveAttributionTitle = 'RetroActive Icon Set (BAXY Themes)';
const String kRetroActiveAttributionAuthor = 'baxysquare';
const String kRetroActiveRepoUrl =
    'https://github.com/baxysquare/baxy-retroarch-themes';
const String kRetroActiveLicenseAssetPath =
    'assets/icons/retroactive/LICENSE.txt';

/// Attribution metadata for the bundled ES-DE System Icon Set library.
const String kEsdeAttributionTitle =
    'ES-DE System Icon Set (System Carousel Color)';
const String kEsdeAttributionAuthor = 'Zoidburg13';
const String kEsdeRepoUrl =
    'https://github.com/Zoidburg13/ES-DE-System-Icon-Set';
const String kEsdeLicenseAssetPath = 'assets/icons/esde/LICENSE.txt';

/// Built-in icon libraries selectable in the icon picker.
enum AppIconLibrary { materialSymbols, retroActive, esde }

/// Parsed components of a persisted icon ID string.
///
/// Supported formats:
/// - `sports_esports` → Material Symbols (rounded fill) using default theme color
/// - `sports_esports@#FF5722` → Material Symbols with explicit custom tint color
/// - `retroactive:nintendo_game_boy` → full-color RetroActive SVG asset
/// - `esde:snes` → full-color ES-DE System Carousel WebP asset
class ParsedAppIconId {
  const ParsedAppIconId({
    required this.baseId,
    required this.library,
    this.customColor,
  });

  final String baseId;
  final AppIconLibrary library;
  final Color? customColor;

  bool get isRetroActive => library == AppIconLibrary.retroActive;
  bool get isEsde => library == AppIconLibrary.esde;
  bool get isMaterialSymbol => library == AppIconLibrary.materialSymbols;
}

/// Formats [color] as an uppercase `#RRGGBB` hex string (alpha is always opaque).
String colorToUpperHex(Color color) {
  final int rgb = color.toARGB32() & 0x00FFFFFF;
  return '#${rgb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
}

/// Parses `#RRGGBB`, `RRGGBB`, `#RGB`, or `RGB` into an opaque [Color], or null.
Color? parseIconHexColor(String? raw) {
  if (raw == null) return null;
  String cleaned = raw.trim();
  if (cleaned.startsWith('#')) {
    cleaned = cleaned.substring(1);
  }
  if (cleaned.length == 3) {
    cleaned = cleaned.split('').map((String c) => '$c$c').join();
  }
  if (cleaned.length != 6) return null;
  final int? rgb = int.tryParse(cleaned, radix: 16);
  if (rgb == null) return null;
  return Color(0xFF000000 | rgb);
}

/// Parses a persisted icon ID string into its base ID, library, and optional
/// custom Material Symbol color.
ParsedAppIconId? parseAppIconId(String? rawId) {
  if (rawId == null) return null;
  final String trimmed = rawId.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith(kRetroActiveIconPrefix)) {
    return ParsedAppIconId(
      baseId: trimmed,
      library: AppIconLibrary.retroActive,
    );
  }
  if (trimmed.startsWith(kEsdeIconPrefix)) {
    return ParsedAppIconId(
      baseId: trimmed,
      library: AppIconLibrary.esde,
    );
  }
  final int sepIdx = trimmed.indexOf(kIconColorSeparator);
  if (sepIdx > 0) {
    final String base = trimmed.substring(0, sepIdx).trim();
    final String colorPart = trimmed.substring(sepIdx + 1).trim();
    final Color? customColor = parseIconHexColor(colorPart);
    if (base.isEmpty) return null;
    return ParsedAppIconId(
      baseId: base,
      library: AppIconLibrary.materialSymbols,
      customColor: customColor,
    );
  }
  return ParsedAppIconId(
    baseId: trimmed,
    library: AppIconLibrary.materialSymbols,
  );
}

/// Encodes [baseId] and an optional [customColor] (for Material Symbols only)
/// into the canonical persisted icon ID string.
String formatAppIconId(String baseId, {Color? customColor}) {
  final String trimmed = baseId.trim();
  if (trimmed.startsWith(kRetroActiveIconPrefix) ||
      trimmed.startsWith(kEsdeIconPrefix) ||
      customColor == null) {
    return trimmed;
  }
  final int sepIdx = trimmed.indexOf(kIconColorSeparator);
  final String cleanBase = sepIdx > 0 ? trimmed.substring(0, sepIdx) : trimmed;
  return '$cleanBase$kIconColorSeparator${colorToUpperHex(customColor)}';
}

/// A built-in icon option from Google Material Symbols (rounded fill),
/// RetroActive SVG, or ES-DE System Icon Set WebP libraries.
class CategoryIconOption {
  const CategoryIconOption({
    required this.id,
    required this.label,
    required this.group,
    this.icon,
    this.assetPath,
    this.library = AppIconLibrary.materialSymbols,
    this.keywords = const <String>[],
    this.popularity = 0,
    this.searchCorpus,
  }) : assert(icon != null || assetPath != null);

  /// Stable icon identifier persisted in settings and backups
  /// (e.g. `sports_esports`, `retroactive:nintendo_game_boy`, or `esde:snes`).
  final String id;

  /// Human-readable display label used for search and accessibility tooltips.
  final String label;

  /// Compile-time constant rounded Material Symbol [IconData] when
  /// [library] is [AppIconLibrary.materialSymbols].
  final IconData? icon;

  /// Bundled asset path when [library] is [AppIconLibrary.retroActive] (SVG)
  /// or [AppIconLibrary.esde] (WebP).
  final String? assetPath;

  /// Which built-in icon library this option belongs to.
  final AppIconLibrary library;

  /// Swipeable category tab name inside its library.
  final String group;

  /// Extra terms matched when searching in the icon picker.
  final List<String> keywords;

  /// Popularity score (higher = shown earlier in Material Symbols).
  final int popularity;

  /// Optional pre-lowercased search text for fast keystroke filtering.
  final String? searchCorpus;

  bool get isRetroActive => library == AppIconLibrary.retroActive;
  bool get isEsde => library == AppIconLibrary.esde;
  bool get isFullColorAsset => isRetroActive || isEsde;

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

/// Unified icon widget that renders:
/// - Full-color RetroActive SVGs (`retroactive:<slug>`)
/// - Full-color ES-DE System Carousel WebPs (`esde:<slug>`)
/// - Google Material Symbols (with optional persisted `@#RRGGBB` custom tint)
/// - Optional [fallbackIcon] when [iconId] is null or unrecognized.
class AppCategoryIcon extends StatelessWidget {
  const AppCategoryIcon({
    super.key,
    required this.iconId,
    this.fallbackIcon,
    this.size = 16,
    this.color,
    this.semanticLabel,
  });

  final String? iconId;
  final IconData? fallbackIcon;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ParsedAppIconId? parsed = parseAppIconId(iconId);
    if (parsed != null) {
      if (parsed.isRetroActive) {
        final CategoryIconOption? retro = retroActiveIconOptionFor(
          parsed.baseId,
        );
        if (retro?.assetPath != null) {
          return SvgPicture.asset(
            retro!.assetPath!,
            width: size,
            height: size,
            fit: BoxFit.contain,
            semanticsLabel: semanticLabel ?? retro.label,
          );
        }
      } else if (parsed.isEsde) {
        final CategoryIconOption? esde = esdeIconOptionFor(parsed.baseId);
        if (esde?.assetPath != null) {
          return Image.asset(
            esde!.assetPath!,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            semanticLabel: semanticLabel ?? esde.label,
          );
        }
      } else {
        final IconData? glyph = kMaterialSymbolsRoundedIcons[parsed.baseId];
        if (glyph != null) {
          return CategorySymbolIcon(
            icon: glyph,
            size: size,
            color: parsed.customColor ?? color,
            semanticLabel: semanticLabel,
          );
        }
      }
    }
    if (fallbackIcon != null) {
      return CategorySymbolIcon(
        icon: fallbackIcon!,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
      );
    }
    return const SizedBox.shrink();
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

List<CategoryIconOption> _buildMaterialCatalog() {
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
        library: AppIconLibrary.materialSymbols,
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

List<CategoryIconOption>? _cachedMaterialCatalog;
Map<String, CategoryIconOption>? _cachedMaterialById;
Map<String, List<CategoryIconOption>>? _cachedMaterialByGroup;
List<String>? _cachedMaterialGroups;

void _ensureMaterialCatalogInitialized() {
  if (_cachedMaterialCatalog != null) return;
  final List<CategoryIconOption> catalog = _buildMaterialCatalog();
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

  _cachedMaterialCatalog = catalog;
  _cachedMaterialById = Map<String, CategoryIconOption>.unmodifiable(byId);
  _cachedMaterialByGroup = Map<String, List<CategoryIconOption>>.unmodifiable(<
    String,
    List<CategoryIconOption>
  >{
    kAllIconsGroup: catalog,
    for (final String group in sortedGroupNames)
      group: List<CategoryIconOption>.unmodifiable(byGroup[group]!),
  });
  _cachedMaterialGroups = List<String>.unmodifiable(<String>[
    kAllIconsGroup,
    ...sortedGroupNames,
  ]);
}

List<CategoryIconOption>? _cachedRetroCatalog;
Map<String, CategoryIconOption>? _cachedRetroById;
Map<String, List<CategoryIconOption>>? _cachedRetroByGroup;
List<String>? _cachedRetroGroups;

void _ensureRetroCatalogInitialized() {
  if (_cachedRetroCatalog != null) return;
  final List<CategoryIconOption> catalog = <CategoryIconOption>[];
  final Map<String, CategoryIconOption> byId = <String, CategoryIconOption>{};
  final Map<String, List<CategoryIconOption>> byGroup =
      <String, List<CategoryIconOption>>{};

  for (final RetroActiveIconEntry entry in kRetroActiveIconEntries) {
    final StringBuffer corpus = StringBuffer()
      ..write(entry.label.toLowerCase())
      ..write(' ')
      ..write(entry.id.toLowerCase())
      ..write(' ')
      ..write(entry.group.toLowerCase());
    for (final String kw in entry.keywords) {
      corpus
        ..write(' ')
        ..write(kw.toLowerCase());
    }
    final CategoryIconOption option = CategoryIconOption(
      id: entry.id,
      label: entry.label,
      assetPath: entry.assetPath,
      group: entry.group,
      library: AppIconLibrary.retroActive,
      keywords: entry.keywords,
      searchCorpus: corpus.toString(),
    );
    catalog.add(option);
    byId[option.id] = option;
    byGroup
        .putIfAbsent(option.group, () => <CategoryIconOption>[])
        .add(option);
  }

  final List<String> orderedGroups = <String>[
    for (final String g in kRetroActiveCategoryOrder)
      if (byGroup.containsKey(g)) g,
    for (final String g in byGroup.keys)
      if (!kRetroActiveCategoryOrder.contains(g)) g,
  ];

  _cachedRetroCatalog = List<CategoryIconOption>.unmodifiable(catalog);
  _cachedRetroById = Map<String, CategoryIconOption>.unmodifiable(byId);
  _cachedRetroByGroup = Map<String, List<CategoryIconOption>>.unmodifiable(<
    String,
    List<CategoryIconOption>
  >{
    kAllIconsGroup: _cachedRetroCatalog!,
    for (final String g in orderedGroups)
      g: List<CategoryIconOption>.unmodifiable(byGroup[g]!),
  });
  _cachedRetroGroups = List<String>.unmodifiable(<String>[
    kAllIconsGroup,
    ...orderedGroups,
  ]);
}

List<CategoryIconOption>? _cachedEsdeCatalog;
Map<String, CategoryIconOption>? _cachedEsdeById;
Map<String, List<CategoryIconOption>>? _cachedEsdeByGroup;
List<String>? _cachedEsdeGroups;

void _ensureEsdeCatalogInitialized() {
  if (_cachedEsdeCatalog != null) return;
  final List<CategoryIconOption> catalog = <CategoryIconOption>[];
  final Map<String, CategoryIconOption> byId = <String, CategoryIconOption>{};
  final Map<String, List<CategoryIconOption>> byGroup =
      <String, List<CategoryIconOption>>{};

  for (final EsdeIconEntry entry in kEsdeIconEntries) {
    final StringBuffer corpus = StringBuffer()
      ..write(entry.label.toLowerCase())
      ..write(' ')
      ..write(entry.id.toLowerCase())
      ..write(' ')
      ..write(entry.group.toLowerCase());
    for (final String kw in entry.keywords) {
      corpus
        ..write(' ')
        ..write(kw.toLowerCase());
    }
    final CategoryIconOption option = CategoryIconOption(
      id: entry.id,
      label: entry.label,
      assetPath: entry.assetPath,
      group: entry.group,
      library: AppIconLibrary.esde,
      keywords: entry.keywords,
      searchCorpus: corpus.toString(),
    );
    catalog.add(option);
    byId[option.id] = option;
    byGroup
        .putIfAbsent(option.group, () => <CategoryIconOption>[])
        .add(option);
  }

  final List<String> orderedGroups = <String>[
    for (final String g in kEsdeCategoryOrder)
      if (byGroup.containsKey(g)) g,
    for (final String g in byGroup.keys)
      if (!kEsdeCategoryOrder.contains(g)) g,
  ];

  _cachedEsdeCatalog = List<CategoryIconOption>.unmodifiable(catalog);
  _cachedEsdeById = Map<String, CategoryIconOption>.unmodifiable(byId);
  _cachedEsdeByGroup = Map<String, List<CategoryIconOption>>.unmodifiable(<
    String,
    List<CategoryIconOption>
  >{
    kAllIconsGroup: _cachedEsdeCatalog!,
    for (final String g in orderedGroups)
      g: List<CategoryIconOption>.unmodifiable(byGroup[g]!),
  });
  _cachedEsdeGroups = List<String>.unmodifiable(<String>[
    kAllIconsGroup,
    ...orderedGroups,
  ]);
}

/// Complete built-in library of Google Material Symbols (rounded fill) icons.
List<CategoryIconOption> get kCategoryIconOptions {
  _ensureMaterialCatalogInitialized();
  return _cachedMaterialCatalog!;
}

/// Ordered tab labels for Material Symbols in the icon picker (`All` first).
List<String> get kCategoryIconGroups {
  _ensureMaterialCatalogInitialized();
  return _cachedMaterialGroups!;
}

/// Complete built-in library of RetroActive SVG icons.
List<CategoryIconOption> get kRetroActiveIconOptions {
  _ensureRetroCatalogInitialized();
  return _cachedRetroCatalog!;
}

/// Ordered tab labels for RetroActive in the icon picker (`All` first).
List<String> get kRetroActiveIconGroups {
  _ensureRetroCatalogInitialized();
  return _cachedRetroGroups!;
}

/// Complete built-in library of ES-DE System Carousel WebP icons.
List<CategoryIconOption> get kEsdeIconOptions {
  _ensureEsdeCatalogInitialized();
  return _cachedEsdeCatalog!;
}

/// Ordered tab labels for ES-DE in the icon picker (`All` first).
List<String> get kEsdeIconGroups {
  _ensureEsdeCatalogInitialized();
  return _cachedEsdeGroups!;
}

/// Looks up a RetroActive [CategoryIconOption] by [iconId], or null.
CategoryIconOption? retroActiveIconOptionFor(String? iconId) {
  if (iconId == null || !iconId.startsWith(kRetroActiveIconPrefix)) {
    return null;
  }
  _ensureRetroCatalogInitialized();
  return _cachedRetroById![iconId];
}

/// Looks up an ES-DE [CategoryIconOption] by [iconId], or null.
CategoryIconOption? esdeIconOptionFor(String? iconId) {
  if (iconId == null || !iconId.startsWith(kEsdeIconPrefix)) {
    return null;
  }
  _ensureEsdeCatalogInitialized();
  return _cachedEsdeById![iconId];
}

/// Looks up the [CategoryIconOption] for any supported [iconId] (Material
/// Symbols with or without `@#RRGGBB`, `retroactive:<slug>`, or `esde:<slug>`),
/// or null.
CategoryIconOption? categoryIconOptionFor(String? iconId) {
  final ParsedAppIconId? parsed = parseAppIconId(iconId);
  if (parsed == null) return null;
  if (parsed.isRetroActive) {
    return retroActiveIconOptionFor(parsed.baseId);
  }
  if (parsed.isEsde) {
    return esdeIconOptionFor(parsed.baseId);
  }
  if (!kMaterialSymbolsRoundedIcons.containsKey(parsed.baseId)) return null;
  _ensureMaterialCatalogInitialized();
  return _cachedMaterialById![parsed.baseId];
}

/// Whether [iconId] resolves to a valid icon in Material Symbols, RetroActive,
/// or ES-DE.
bool hasValidAppIcon(String? iconId) {
  final ParsedAppIconId? parsed = parseAppIconId(iconId);
  if (parsed == null) return false;
  if (parsed.isRetroActive) {
    return retroActiveIconOptionFor(parsed.baseId) != null;
  }
  if (parsed.isEsde) {
    return esdeIconOptionFor(parsed.baseId) != null;
  }
  return kMaterialSymbolsRoundedIcons.containsKey(parsed.baseId);
}

/// Returns the optional custom tint [Color] encoded in [iconId] for Material
/// Symbols, or null for default auto tinting / full-color icon libraries.
Color? categoryIconCustomColorFor(String? iconId) {
  final ParsedAppIconId? parsed = parseAppIconId(iconId);
  if (parsed == null || !parsed.isMaterialSymbol) return null;
  return parsed.customColor;
}

/// Looks up the rounded Material Symbol [IconData] for [iconId], or null when
/// unset, unknown, or when [iconId] is a full-color asset icon.
IconData? categoryIconDataFor(String? iconId) {
  final ParsedAppIconId? parsed = parseAppIconId(iconId);
  if (parsed == null || !parsed.isMaterialSymbol) return null;
  return kMaterialSymbolsRoundedIcons[parsed.baseId];
}

/// Looks up the rounded Material Symbol [IconData] for a folder's [iconId],
/// falling back to [kDefaultFolderIcon] when unset, unknown, or full-color.
IconData folderIconDataFor(String? iconId) =>
    categoryIconDataFor(iconId) ?? kDefaultFolderIcon;

/// Filters [kCategoryIconOptions] (or a specific [group] tab) by [query].
List<CategoryIconOption> searchCategoryIcons(
  String query, {
  String group = kAllIconsGroup,
}) {
  _ensureMaterialCatalogInitialized();
  final List<CategoryIconOption> source =
      _cachedMaterialByGroup![group] ?? const <CategoryIconOption>[];
  final String normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return source;
  return source
      .where((CategoryIconOption option) => option.matchesQuery(normalized))
      .toList(growable: false);
}

/// Filters [kRetroActiveIconOptions] (or a specific [group] tab) by [query].
List<CategoryIconOption> searchRetroActiveIcons(
  String query, {
  String group = kAllIconsGroup,
}) {
  _ensureRetroCatalogInitialized();
  final List<CategoryIconOption> source =
      _cachedRetroByGroup![group] ?? const <CategoryIconOption>[];
  final String normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return source;
  return source
      .where((CategoryIconOption option) => option.matchesQuery(normalized))
      .toList(growable: false);
}

/// Filters [kEsdeIconOptions] (or a specific [group] tab) by [query].
List<CategoryIconOption> searchEsdeIcons(
  String query, {
  String group = kAllIconsGroup,
}) {
  _ensureEsdeCatalogInitialized();
  final List<CategoryIconOption> source =
      _cachedEsdeByGroup![group] ?? const <CategoryIconOption>[];
  final String normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return source;
  return source
      .where((CategoryIconOption option) => option.matchesQuery(normalized))
      .toList(growable: false);
}
