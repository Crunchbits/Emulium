import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart' show TextInputType;
import 'package:html/dom.dart' show Document, Element;
import 'package:http/http.dart' as http;
import 'package:obtainium/app_distribution.dart';
import 'package:obtainium/components/generated_form_model.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/html_parse_isolate.dart';

/// Default note text applied to newly added generic Web Link entries.
const String kWebLinkDefaultNote = 'Link';

/// Default Material Symbols (rounded fill) icon ID applied as the app badge
/// for newly added generic Web Link entries.
const String kWebLinkDefaultBadgeIcon = 'link';

/// Per-app [App.additionalSettings] keys for generic Web Link activity &
/// manual check reminders.
const String kWebLinkLastOpenedAtKey = 'webLinkLastOpenedAt';
const String kWebLinkReminderDaysKey = 'webLinkReminderDays';
const String kWebLinkReminderBaselineAtKey = 'webLinkReminderBaselineAt';
const String kWebLinkReminderNotifiedForCycleKey =
    'webLinkReminderNotifiedForCycle';

/// Preset reminder intervals (in days; 0 = Off) offered in the reminder picker.
const List<int> kWebLinkReminderPresetDays = <int>[0, 7, 14, 30, 60, 90];

/// Whether [app] is a generic bookmark/web-link entry (no install/update).
bool isWebLinkApp(App app) {
  return app.overrideSource == 'WebLink' ||
      app.additionalSettings['webLinkOnly'] == true;
}

/// Returns the timestamp when [app] (a Web Link) was last opened via Emulium,
/// or null if it has never been opened yet.
DateTime? webLinkLastOpenedAt(App app) {
  final Object? raw = app.additionalSettings[kWebLinkLastOpenedAtKey];
  if (raw is! String || raw.trim().isEmpty) return null;
  return DateTime.tryParse(raw.trim())?.toLocal();
}

/// Returns the configured manual-check reminder interval in days for [app]
/// (`0` means reminders are Off).
int webLinkReminderDays(App app) {
  final Object? raw = app.additionalSettings[kWebLinkReminderDaysKey];
  if (raw is int) return raw > 0 ? raw : 0;
  if (raw is num) return raw > 0 ? raw.round() : 0;
  if (raw is String) {
    final int? parsed = int.tryParse(raw.trim());
    return (parsed != null && parsed > 0) ? parsed : 0;
  }
  return 0;
}

/// Baseline timestamp from which [webLinkReminderDays] counts forward:
/// prefers [webLinkLastOpenedAt], falling back to when the reminder/link was
/// initialized or `lastUpdateCheck`.
DateTime? webLinkReminderBaselineAt(App app) {
  final Object? openedRaw = app.additionalSettings[kWebLinkLastOpenedAtKey];
  if (openedRaw is String && openedRaw.trim().isNotEmpty) {
    final DateTime? parsed = DateTime.tryParse(openedRaw.trim());
    if (parsed != null) return parsed.toUtc();
  }
  final Object? baselineRaw =
      app.additionalSettings[kWebLinkReminderBaselineAtKey];
  if (baselineRaw is String && baselineRaw.trim().isNotEmpty) {
    final DateTime? parsed = DateTime.tryParse(baselineRaw.trim());
    if (parsed != null) return parsed.toUtc();
  }
  return app.lastUpdateCheck?.toUtc();
}

/// Returns the next due reminder [DateTime] (local) for [app], or null when
/// reminders are off or no baseline exists.
DateTime? webLinkNextReminderAt(App app) {
  final int days = webLinkReminderDays(app);
  if (days <= 0) return null;
  final DateTime? baseline = webLinkReminderBaselineAt(app);
  if (baseline == null) return null;
  return baseline.add(Duration(days: days)).toLocal();
}

/// Whether [app] is a Web Link whose manual-check reminder is currently due.
bool isWebLinkReminderDue(App app, {DateTime? now}) {
  if (!isWebLinkApp(app)) return false;
  final DateTime? nextDue = webLinkNextReminderAt(app);
  if (nextDue == null) return false;
  final DateTime current = now ?? DateTime.now();
  return !current.isBefore(nextDue);
}

String? _currentWebLinkReminderCycleToken(App app) {
  final int days = webLinkReminderDays(app);
  final DateTime? baseline = webLinkReminderBaselineAt(app);
  if (days <= 0 || baseline == null) return null;
  return '${baseline.toIso8601String()}|$days';
}

/// Whether a background check should post a reminder notification for [app]
/// (due AND not yet notified for the current open/reminder cycle).
bool shouldNotifyWebLinkReminder(App app, {DateTime? now}) {
  if (!isWebLinkReminderDue(app, now: now)) return false;
  final String? token = _currentWebLinkReminderCycleToken(app);
  if (token == null) return false;
  final Object? notified =
      app.additionalSettings[kWebLinkReminderNotifiedForCycleKey];
  return notified != token;
}

/// Returns a copy of [app] with its Web Link `lastOpenedAt` stamped to [now]
/// and its reminder cycle reset.
App withWebLinkOpenedNow(App app, {DateTime? now}) {
  final String iso = (now ?? DateTime.now()).toUtc().toIso8601String();
  final Map<String, dynamic> updated = Map<String, dynamic>.from(
    app.additionalSettings,
  );
  updated[kWebLinkLastOpenedAtKey] = iso;
  updated[kWebLinkReminderBaselineAtKey] = iso;
  updated.remove(kWebLinkReminderNotifiedForCycleKey);
  return app.copyWith(additionalSettings: updated);
}

/// Returns a copy of [app] with its reminder interval set to [days] (`0` = Off).
App withWebLinkReminderDays(App app, int days, {DateTime? now}) {
  final int normalized = days > 0 ? days : 0;
  final Map<String, dynamic> updated = Map<String, dynamic>.from(
    app.additionalSettings,
  );
  if (normalized <= 0) {
    updated.remove(kWebLinkReminderDaysKey);
    updated.remove(kWebLinkReminderNotifiedForCycleKey);
  } else {
    updated[kWebLinkReminderDaysKey] = normalized;
    final Object? openedRaw = updated[kWebLinkLastOpenedAtKey];
    if (openedRaw is! String || openedRaw.trim().isEmpty) {
      updated[kWebLinkReminderBaselineAtKey] =
          (now ?? DateTime.now()).toUtc().toIso8601String();
    }
    updated.remove(kWebLinkReminderNotifiedForCycleKey);
  }
  return app.copyWith(additionalSettings: updated);
}

/// Returns a copy of [app] marked as notified for the current reminder cycle
/// so subsequent background wake-ups do not re-notify until opened or edited.
App withWebLinkReminderNotified(App app) {
  final String? token = _currentWebLinkReminderCycleToken(app);
  if (token == null) return app;
  final Map<String, dynamic> updated = Map<String, dynamic>.from(
    app.additionalSettings,
  );
  updated[kWebLinkReminderNotifiedForCycleKey] = token;
  return app.copyWith(additionalSettings: updated);
}

/// Extracted metadata from an arbitrary website's HTML `<head>`.
class WebLinkParsedMetadata {
  const WebLinkParsedMetadata({this.title, this.siteName, this.iconUrl});

  final String? title;
  final String? siteName;
  final String? iconUrl;
}

String _cleanHostname(Uri uri) {
  String host = uri.host.trim().toLowerCase();
  if (host.startsWith('www.')) {
    host = host.substring(4);
  }
  return host;
}

bool _isSvgHref(String href, String? typeAttr) {
  final String lowerType = (typeAttr ?? '').toLowerCase();
  if (lowerType.contains('svg')) return true;
  final Uri? parsed = Uri.tryParse(href);
  final String path = (parsed?.path ?? href).toLowerCase();
  return path.endsWith('.svg');
}

int _parseLargestIconDimension(String? sizesAttr) {
  if (sizesAttr == null || sizesAttr.trim().isEmpty) return 0;
  int best = 0;
  for (final RegExpMatch m in RegExp(r'(\d+)\s*[xX]\s*(\d+)').allMatches(
    sizesAttr,
  )) {
    final int w = int.tryParse(m.group(1) ?? '') ?? 0;
    final int h = int.tryParse(m.group(2) ?? '') ?? 0;
    final int dim = w > h ? w : h;
    if (dim > best) best = dim;
  }
  return best;
}

/// Parses site title, site name, and best raster favicon/touch-icon URL from
/// [doc] resolved against [pageUri].
WebLinkParsedMetadata parseWebLinkMetadataDocument(Document doc, Uri pageUri) {
  String? cleanText(String? raw) {
    if (raw == null) return null;
    final String collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    return collapsed.isEmpty ? null : collapsed;
  }

  final String? title =
      cleanText(
        doc
            .querySelector('meta[property="og:title"]')
            ?.attributes['content'],
      ) ??
      cleanText(
        doc
            .querySelector('meta[name="twitter:title"]')
            ?.attributes['content'],
      ) ??
      cleanText(doc.querySelector('title')?.text);

  final String? siteName = cleanText(
    doc
        .querySelector('meta[property="og:site_name"]')
        ?.attributes['content'],
  );

  // Pick the highest-priority raster icon:
  // 1. apple-touch-icon (usually crisp 120–180px PNG)
  // 2. <link rel="icon"> / <link rel="shortcut icon"> (raster preferred over SVG)
  String? bestIconUrl;
  int bestScore = -1;

  for (final Element link in doc.querySelectorAll('link[rel][href]')) {
    final String rel = (link.attributes['rel'] ?? '').toLowerCase();
    final String href = (link.attributes['href'] ?? '').trim();
    if (href.isEmpty || href.startsWith('data:')) continue;
    final String? typeAttr = link.attributes['type'];
    if (_isSvgHref(href, typeAttr)) continue;

    final bool isTouchIcon = rel.contains('apple-touch-icon');
    final bool isStdIcon =
        rel.split(RegExp(r'\s+')).contains('icon') ||
        rel.contains('shortcut icon');
    if (!isTouchIcon && !isStdIcon) continue;

    Uri? resolved;
    try {
      resolved = pageUri.resolve(href);
    } catch (_) {
      continue;
    }
    if (resolved.scheme != 'http' && resolved.scheme != 'https') continue;

    final int dim = _parseLargestIconDimension(link.attributes['sizes']);
    final int score = (isTouchIcon ? 10000 : 1000) + dim;
    if (score > bestScore) {
      bestScore = score;
      bestIconUrl = resolved.toString();
    }
  }

  return WebLinkParsedMetadata(
    title: title,
    siteName: siteName,
    iconUrl: bestIconUrl,
  );
}

/// Generic bookmark / web-link source.
///
/// Never auto-selected (so [HTML] remains the catch-all fallback for APK
/// scraping); selected via the "Add as Web Link" toggle or Override source.
/// Always succeeds even if the target site blocks scraping, falling back to
/// the domain name and favicon URL.
class WebLink extends AppSource {
  WebLink() {
    name = 'Web Link';
    hosts = [];
    enforceTrackOnly = true;
    neverAutoSelect = true;
    allowOverride = true;
  }

  @override
  List<List<GeneratedFormItem>> get additionalSourceAppSpecificSettingFormItems =>
      <List<GeneratedFormItem>>[
        <GeneratedFormItem>[
          GeneratedFormTextField(
            kWebLinkReminderDaysKey,
            label: tr('webLinkReminderDaysLabel'),
            required: false,
            value: '',
            textInputType: TextInputType.number,
            additionalValidators: [
              (String? value) {
                final String trimmed = (value ?? '').trim();
                if (trimmed.isEmpty) return null;
                final int? parsed = int.tryParse(trimmed);
                if (parsed == null || parsed < 0 || parsed > 3650) {
                  return tr('invalidInput');
                }
                return null;
              },
            ],
          ),
        ],
      ];

  static const String _browserUserAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  @override
  String sourceSpecificStandardizeURL(String url, {bool forSelection = false}) {
    final String trimmed = url.trim();
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.trim().isEmpty) {
      throw InvalidURLError(name);
    }
    return uri.toString();
  }

  Future<bool> _urlReturnsRasterImage(Uri uri) async {
    try {
      final http.Response res = await http
          .head(uri, headers: const {'User-Agent': _browserUserAgent})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final String ct = (res.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('svg') || ct.contains('html') || ct.contains('text/')) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<APKDetails> getLatestAPKDetails(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    final Uri pageUri = Uri.parse(standardUrl);
    final String cleanHost = _cleanHostname(pageUri);

    String? title;
    String? siteName;
    String? iconUrl;

    try {
      final http.Response res = await http
          .get(
            pageUri,
            headers: const <String, String>{
              'User-Agent': _browserUserAgent,
              'Accept':
                  'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final String contentType = (res.headers['content-type'] ?? '')
            .toLowerCase();
        if (contentType.isEmpty ||
            contentType.contains('html') ||
            contentType.contains('xml')) {
          final Document doc = await parseHtmlOffIsolate(res.body);
          final WebLinkParsedMetadata meta = parseWebLinkMetadataDocument(
            doc,
            res.request?.url ?? pageUri,
          );
          title = meta.title;
          siteName = meta.siteName;
          iconUrl = meta.iconUrl;
        }
      }
    } catch (_) {
      // Sites behind bot walls or offline links still add cleanly using host
      // and favicon fallbacks.
    }

    if (iconUrl == null || iconUrl.isEmpty) {
      final Uri rootFavicon = pageUri.resolve('/favicon.ico');
      if (await _urlReturnsRasterImage(rootFavicon)) {
        iconUrl = rootFavicon.toString();
      } else if (AppDistribution.allowDuckDuckGoFavicons &&
          cleanHost.isNotEmpty) {
        iconUrl = 'https://icons.duckduckgo.com/ip3/$cleanHost.ico';
      } else {
        iconUrl = rootFavicon.toString();
      }
    }

    final String resolvedTitle =
        (title != null && title.isNotEmpty)
        ? title
        : (cleanHost.isNotEmpty ? cleanHost : standardUrl);
    final String resolvedAuthor =
        (siteName != null && siteName.isNotEmpty)
        ? siteName
        : (cleanHost.isNotEmpty ? cleanHost : name);

    return APKDetails(
      '',
      getApkUrlsFromUrls(const <String>[]),
      AppNames(resolvedAuthor, resolvedTitle),
      iconUrl: iconUrl,
    );
  }

  @override
  App postProcessApp(App app) {
    final Map<String, dynamic> updated = Map<String, dynamic>.from(
      app.additionalSettings,
    );
    updated['trackOnly'] = true;
    updated['webLinkOnly'] = true;
    if (updated[kWebLinkReminderBaselineAtKey] == null) {
      updated[kWebLinkReminderBaselineAtKey] = DateTime.now()
          .toUtc()
          .toIso8601String();
    }
    final String existingNote = (updated['about'] as String? ?? '').trim();
    if (existingNote.isEmpty && updated['webLinkNoteCustomized'] != true) {
      updated['about'] = kWebLinkDefaultNote;
    }
    final String existingBadge = (updated['badgeIcon'] as String? ?? '').trim();
    if (existingBadge.isEmpty && updated['webLinkBadgeCustomized'] != true) {
      updated['badgeIcon'] = kWebLinkDefaultBadgeIcon;
    }
    return app.copyWith(additionalSettings: updated);
  }
}
