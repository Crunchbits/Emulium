import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/app_sources/codeberg.dart';
import 'package:obtainium/app_sources/direct_apk_link.dart';
import 'package:obtainium/app_sources/fdroid.dart';
import 'package:obtainium/app_sources/gitcode.dart';
import 'package:obtainium/app_sources/gitee.dart';
import 'package:obtainium/app_sources/github.dart';
import 'package:obtainium/app_sources/gitlab.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/providers/settings_provider.dart' show hapticSelection;
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/theme/app_dialog_theme.dart';
import 'package:obtainium/widgets/app_toast.dart';

/// Choice returned by the confirmation dialog when existing notes are present.
enum DescriptionApplyAction { replace, append, cancel }

const Set<String> _kBinaryExtensions = <String>{
  'apk',
  'apks',
  'xapk',
  'apkm',
  'aab',
  'zip',
  '7z',
  'rar',
  'tar',
  'gz',
  'tgz',
  'xz',
  'bin',
  'iso',
  'img',
  'pdf',
};

/// Cleans up a fetched source description into concise, readable plain text.
String? normalizeFetchedDescription(String? raw, {int maxLength = 420}) {
  if (raw == null) return null;
  String text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (text.isEmpty) return null;

  // Strip basic HTML tags if a source returned HTML fragments inside JSON/meta.
  if (text.contains('<') && text.contains('>')) {
    text = parse(text).body?.text ?? text;
  }

  // Collapse repeated horizontal whitespace while preserving single paragraph breaks.
  final List<String> lines = text
      .split('\n')
      .map((String line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .where((String line) => line.isNotEmpty)
      .toList();
  if (lines.isEmpty) return null;

  String cleaned = lines.join('\n').trim();
  if (cleaned.isEmpty) return null;

  if (maxLength > 0 && cleaned.length > maxLength) {
    final String slice = cleaned.substring(0, maxLength);
    final int lastSpace = slice.lastIndexOf(RegExp(r'\s'));
    cleaned = '${(lastSpace > maxLength ~/ 2 ? slice.substring(0, lastSpace) : slice).trimRight()}…';
  }
  return cleaned;
}

/// Whether [url] / [overrideSource] is a candidate for fetching a description.
bool canFetchSourceDescription(String url, {String? overrideSource}) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  if (overrideSource == 'DirectAPKLink') return false;
  if (isGooglePlayUrl(trimmed)) return true;
  final Uri? uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'https://$trimmed',
  );
  if (uri == null || uri.host.trim().isEmpty) return false;
  final String pathLower = uri.path.toLowerCase();
  final int dot = pathLower.lastIndexOf('.');
  if (dot >= 0 && dot < pathLower.length - 1) {
    final String ext = pathLower.substring(dot + 1);
    if (_kBinaryExtensions.contains(ext)) {
      return false;
    }
  }
  return true;
}

/// Whether fetched description should be applied directly without confirmation
/// (empty notes, or a generic Web Link still holding its default `"Link"` note).
bool shouldAutoApplyFetchedDescription({
  required String currentNotes,
  required bool isWebLink,
}) {
  final String trimmed = currentNotes.trim();
  if (trimmed.isEmpty) return true;
  if (isWebLink &&
      trimmed.toLowerCase() == kWebLinkDefaultNote.toLowerCase()) {
    return true;
  }
  return false;
}

/// Extracts a concise description from an arbitrary HTML document (or Google Play
/// listing HTML when [isGooglePlay] is true).
String? extractDescriptionFromHtml(
  String rawHtml, {
  bool isGooglePlay = false,
}) {
  if (rawHtml.trim().isEmpty) return null;
  final dom.Document doc = parse(rawHtml);

  String? metaContent(String selector) {
    final String? content = doc
        .querySelector(selector)
        ?.attributes['content']
        ?.trim();
    if (content == null || content.isEmpty) return null;
    return content;
  }

  String? jsonLdDescription() {
    for (final dom.Element script in doc.querySelectorAll(
      'script[type="application/ld+json"]',
    )) {
      final String text = script.text.trim();
      if (text.isEmpty) continue;
      try {
        final dynamic decoded = jsonDecode(text);
        final List<dynamic> items = decoded is List ? decoded : <dynamic>[decoded];
        for (final dynamic item in items) {
          if (item is Map && item['description'] is String) {
            final String desc = (item['description'] as String).trim();
            if (desc.isNotEmpty) return desc;
          }
        }
      } catch (_) {
        // Ignore malformed JSON-LD.
      }
    }
    return null;
  }

  if (isGooglePlay) {
    // Prefer shorter summary/meta description per user preference, falling back
    // to JSON-LD and the first paragraph of "About this app".
    final List<String?> candidates = <String?>[
      metaContent('meta[name="description"]'),
      metaContent('meta[property="og:description"]'),
      jsonLdDescription(),
      doc.querySelector('[data-g-id="description"]')?.text,
    ];
    for (final String? candidate in candidates) {
      final String? normalized = normalizeFetchedDescription(candidate);
      if (normalized != null) return normalized;
    }
    return null;
  }

  // F-Droid / IzzyOnDroid HTML package pages expose a dedicated summary element.
  final String? fdroidSummary = doc
      .querySelector('.package-summary')
      ?.text
      .trim();
  if (fdroidSummary != null && fdroidSummary.isNotEmpty) {
    final String? normalized = normalizeFetchedDescription(fdroidSummary);
    if (normalized != null) return normalized;
  }

  final List<String?> candidates = <String?>[
    metaContent('meta[property="og:description"]'),
    metaContent('meta[name="description"]'),
    metaContent('meta[name="twitter:description"]'),
    metaContent('meta[property="twitter:description"]'),
    jsonLdDescription(),
  ];
  for (final String? candidate in candidates) {
    final String? normalized = normalizeFetchedDescription(candidate);
    if (normalized != null) return normalized;
  }
  return null;
}

/// Extracts a concise description from a JSON API response body.
String? extractDescriptionFromJson(
  String rawJson, {
  List<String> keys = const <String>['summary', 'description'],
}) {
  if (rawJson.trim().isEmpty) return null;
  try {
    final dynamic decoded = jsonDecode(rawJson);
    if (decoded is Map) {
      for (final String key in keys) {
        final dynamic val = decoded[key];
        if (val is String && val.trim().isNotEmpty) {
          return normalizeFetchedDescription(val);
        }
        if (val is Map) {
          // Localized maps (e.g., F-Droid index / metadata: {'en-US': '...'})
          final dynamic en = val['en-US'] ?? val['en'] ?? val.values.firstOrNull;
          if (en is String && en.trim().isNotEmpty) {
            return normalizeFetchedDescription(en);
          }
        }
      }
    }
  } catch (_) {
    // Ignore malformed JSON.
  }
  return null;
}

String? _extractTwoSegmentRepoPath(Uri uri) {
  final List<String> segs = uri.pathSegments
      .where((String s) => s.trim().isNotEmpty)
      .toList();
  if (segs.length < 2) return null;
  final String owner = segs[0];
  String repo = segs[1];
  if (repo.endsWith('.git')) {
    repo = repo.substring(0, repo.length - 4);
  }
  if (owner.isEmpty || repo.isEmpty) return null;
  return '$owner/$repo';
}

/// Attempts to fetch a concise description for [url] using source-specific APIs
/// where available (GitHub, GitLab, Codeberg/Forgejo, Gitee, GitCode, F-Droid,
/// Google Play) and falling back to HTML `<meta>` / JSON-LD extraction for
/// generic Web Links and other web sources. Returns `null` when unavailable.
Future<String?> fetchSourceDescription(
  String url, {
  String? overrideSource,
  Map<String, dynamic> additionalSettings = const <String, dynamic>{},
}) async {
  final String trimmed = url.trim();
  if (!canFetchSourceDescription(trimmed, overrideSource: overrideSource)) {
    return null;
  }

  final SourceProvider provider = SourceProvider();
  AppSource? source;
  try {
    source = provider.getSource(trimmed, overrideSource: overrideSource);
  } catch (_) {
    source = WebLink();
  }
  if (source is DirectAPKLink) return null;

  final String normalizedUrl = trimmed.contains('://')
      ? trimmed
      : 'https://$trimmed';
  final Uri? uri = Uri.tryParse(normalizedUrl);

  Future<http.Response?> safeGet(String targetUrl) async {
    try {
      final http.Response res = await source!
          .sourceRequest(targetUrl, additionalSettings)
          .timeout(const Duration(seconds: 12));
      return res;
    } catch (_) {
      return null;
    }
  }

  // 1. Google Play Store listings (public HTML page).
  if (source is GooglePlay || isGooglePlayUrl(trimmed)) {
    final String? pkg = extractGooglePlayPackageId(trimmed);
    if (pkg != null) {
      final String playUrl =
          'https://play.google.com/store/apps/details?id=$pkg&hl=en&gl=US';
      final http.Response? res = await safeGet(playUrl);
      if (res != null && res.statusCode == 200) {
        final String? desc = extractDescriptionFromHtml(
          res.body,
          isGooglePlay: true,
        );
        if (desc != null) return desc;
      }
    }
    return null;
  }

  // 2. GitHub REST API (honors configured GitHub PAT via GitHub.sourceRequest).
  if (source is GitHub && uri != null) {
    final String? repoPath = _extractTwoSegmentRepoPath(uri);
    if (repoPath != null) {
      final http.Response? apiRes = await safeGet(
        'https://api.github.com/repos/$repoPath',
      );
      if (apiRes != null && apiRes.statusCode == 200) {
        final String? desc = extractDescriptionFromJson(
          apiRes.body,
          keys: const <String>['description'],
        );
        if (desc != null) return desc;
      }
    }
  }

  // 3. GitLab REST API.
  if (source is GitLab && uri != null) {
    final List<String> segs = uri.pathSegments
        .where((String s) => s.trim().isNotEmpty)
        .takeWhile((String s) => s != '-')
        .toList();
    if (segs.length >= 2) {
      final String projectPath = Uri.encodeComponent(segs.join('/'));
      final http.Response? apiRes = await safeGet(
        '${uri.scheme}://${uri.host}/api/v4/projects/$projectPath',
      );
      if (apiRes != null && apiRes.statusCode == 200) {
        final String? desc = extractDescriptionFromJson(
          apiRes.body,
          keys: const <String>['description'],
        );
        if (desc != null) return desc;
      }
    }
  }

  // 4. Codeberg / Forgejo / Gitea REST API.
  if (source is Codeberg && uri != null) {
    final String? repoPath = _extractTwoSegmentRepoPath(uri);
    if (repoPath != null) {
      final http.Response? apiRes = await safeGet(
        '${uri.scheme}://${uri.host}/api/v1/repos/$repoPath',
      );
      if (apiRes != null && apiRes.statusCode == 200) {
        final String? desc = extractDescriptionFromJson(
          apiRes.body,
          keys: const <String>['description'],
        );
        if (desc != null) return desc;
      }
    }
  }

  // 5. Gitee REST API.
  if (source is Gitee && uri != null) {
    final String? repoPath = _extractTwoSegmentRepoPath(uri);
    if (repoPath != null) {
      final http.Response? apiRes = await safeGet(
        'https://gitee.com/api/v5/repos/$repoPath',
      );
      if (apiRes != null && apiRes.statusCode == 200) {
        final String? desc = extractDescriptionFromJson(
          apiRes.body,
          keys: const <String>['description'],
        );
        if (desc != null) return desc;
      }
    }
  }

  // 6. GitCode REST API.
  if (source is GitCode && uri != null) {
    final String? repoPath = _extractTwoSegmentRepoPath(uri);
    if (repoPath != null) {
      final http.Response? apiRes = await safeGet(
        'https://api.gitcode.com/api/v5/repos/$repoPath',
      );
      if (apiRes != null && apiRes.statusCode == 200) {
        final String? desc = extractDescriptionFromJson(
          apiRes.body,
          keys: const <String>['description'],
        );
        if (desc != null) return desc;
      }
    }
  }

  // 7. F-Droid package page summary / HTML meta.
  if (source is FDroid && uri != null) {
    final http.Response? pageRes = await safeGet(normalizedUrl);
    if (pageRes != null && pageRes.statusCode == 200) {
      final String? desc = extractDescriptionFromHtml(pageRes.body);
      if (desc != null) return desc;
    }
  }

  // 8. Universal HTML <meta> / JSON-LD fallback (covers WebLink, IzzyOnDroid,
  //    APKMirror, APKPure, Uptodown, itch.io, SourceForge, HTML, etc., and
  //    serves as fallback if a forge API was rate-limited).
  if (uri != null) {
    final http.Response? pageRes = await safeGet(normalizedUrl);
    if (pageRes != null && pageRes.statusCode == 200) {
      final String contentType =
          (pageRes.headers['content-type'] ?? '').toLowerCase();
      if (contentType.isEmpty ||
          contentType.contains('html') ||
          contentType.contains('xhtml') ||
          contentType.contains('text/plain')) {
        return extractDescriptionFromHtml(pageRes.body);
      }
    }
  }

  return null;
}

/// Shows a confirmation dialog asking whether to replace or append [fetched]
/// onto existing notes (or cancel).
Future<DescriptionApplyAction> showApplyDescriptionDialog(
  BuildContext context, {
  required String fetchedDescription,
}) async {
  final DescriptionApplyAction? choice =
      await showDialog<DescriptionApplyAction>(
        context: context,
        builder: (BuildContext dialogContext) {
          final ThemeData theme = Theme.of(dialogContext);
          final ColorScheme scheme = theme.colorScheme;
          return AlertDialog(
            title: Text(tr('fetchDescriptionConfirmTitle')),
            contentPadding: appDialogContentPadding,
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('fetchDescriptionConfirmBody'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.65,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Text(
                        fetchedDescription,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TvFocusRing(
                borderRadius: BorderRadius.circular(20),
                child: TextButton(
                  key: const ValueKey<String>('fetch_desc_cancel_button'),
                  onPressed: () => Navigator.of(
                    dialogContext,
                  ).pop(DescriptionApplyAction.cancel),
                  child: Text(tr('cancel')),
                ),
              ),
              TvFocusRing(
                borderRadius: BorderRadius.circular(20),
                child: OutlinedButton(
                  key: const ValueKey<String>('fetch_desc_append_button'),
                  onPressed: () => Navigator.of(
                    dialogContext,
                  ).pop(DescriptionApplyAction.append),
                  child: Text(tr('append')),
                ),
              ),
              TvFocusRing(
                borderRadius: BorderRadius.circular(20),
                child: FilledButton(
                  key: const ValueKey<String>('fetch_desc_replace_button'),
                  onPressed: () => Navigator.of(
                    dialogContext,
                  ).pop(DescriptionApplyAction.replace),
                  child: Text(tr('replace')),
                ),
              ),
            ],
          );
        },
      );
  return choice ?? DescriptionApplyAction.cancel;
}

/// Compact button rendered in Notes editing sections (App Edit & Add App) that
/// fetches the source's description and applies it directly (when empty or
/// default Web Link `"Link"` placeholder) or prompts Replace / Append / Cancel.
class FetchSourceDescriptionButton extends StatefulWidget {
  const FetchSourceDescriptionButton({
    super.key,
    required this.urlProvider,
    this.overrideSourceProvider,
    this.additionalSettingsProvider,
    this.isWebLinkProvider,
    required this.notesController,
    this.onNotesUpdated,
    this.fetcherOverride,
  });

  final String Function() urlProvider;
  final String? Function()? overrideSourceProvider;
  final Map<String, dynamic> Function()? additionalSettingsProvider;
  final bool Function()? isWebLinkProvider;
  final TextEditingController notesController;
  final VoidCallback? onNotesUpdated;

  /// Optional test hook overriding [fetchSourceDescription].
  final Future<String?> Function(String url)? fetcherOverride;

  @override
  State<FetchSourceDescriptionButton> createState() =>
      _FetchSourceDescriptionButtonState();
}

class _FetchSourceDescriptionButtonState
    extends State<FetchSourceDescriptionButton> {
  bool _loading = false;

  Future<void> _onPressed() async {
    if (_loading) return;
    hapticSelection();
    final String url = widget.urlProvider().trim();
    final String? overrideSource = widget.overrideSourceProvider?.call();
    if (!canFetchSourceDescription(url, overrideSource: overrideSource)) {
      if (mounted) {
        showAppToast(tr('noDescriptionFound'), context: context);
      }
      return;
    }

    setState(() => _loading = true);
    String? fetched;
    try {
      fetched = widget.fetcherOverride != null
          ? await widget.fetcherOverride!(url)
          : await fetchSourceDescription(
              url,
              overrideSource: overrideSource,
              additionalSettings:
                  widget.additionalSettingsProvider?.call() ??
                  const <String, dynamic>{},
            );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }

    if (!mounted) return;
    final String? normalized = normalizeFetchedDescription(fetched);
    if (normalized == null) {
      showAppToast(tr('noDescriptionFound'), context: context);
      return;
    }

    final String existing = widget.notesController.text;
    final bool isWebLink =
        widget.isWebLinkProvider?.call() ?? (overrideSource == 'WebLink');

    if (shouldAutoApplyFetchedDescription(
      currentNotes: existing,
      isWebLink: isWebLink,
    )) {
      widget.notesController.text = normalized;
      widget.notesController.selection = TextSelection.collapsed(
        offset: normalized.length,
      );
      widget.onNotesUpdated?.call();
      return;
    }

    final DescriptionApplyAction action = await showApplyDescriptionDialog(
      context,
      fetchedDescription: normalized,
    );
    if (!mounted || action == DescriptionApplyAction.cancel) return;

    final String nextText = action == DescriptionApplyAction.append
        ? '${existing.trimRight()}\n\n$normalized'
        : normalized;
    widget.notesController.text = nextText;
    widget.notesController.selection = TextSelection.collapsed(
      offset: nextText.length,
    );
    widget.onNotesUpdated?.call();
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusRing(
      borderRadius: BorderRadius.circular(18),
      child: OutlinedButton.icon(
        key: const ValueKey<String>('fetch_source_description_button'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
        onPressed: _loading ? null : () => unawaited(_onPressed()),
        icon: _loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.description_outlined, size: 16),
        label: Text(
          _loading ? tr('fetchingDescription') : tr('fetchDescription'),
        ),
      ),
    );
  }
}
