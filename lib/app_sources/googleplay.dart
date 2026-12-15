import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' show Document;
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/html_parse_isolate.dart';

/// Display sentinel used when Google Play hides the version behind
/// `"Varies with device"` and no third-party mirror fallback yields a version.
const String kPlayStoreVariesWithDevice = 'Varies with device';

/// Whether [version] represents Google Play's `"Varies with device"` marker.
bool isPlayStoreVariesWithDeviceVersion(String? version) {
  if (version == null) return false;
  final String normalized = version.trim().toLowerCase();
  return normalized == 'varies with device' ||
      normalized == 'varies' ||
      normalized.startsWith('varies with device');
}

/// Whether [url] points to a Google Play app listing (`play.google.com` or
/// `market://details?id=...`).
bool isGooglePlayUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  if (uri.scheme.toLowerCase() == 'market' &&
      uri.host.toLowerCase() == 'details' &&
      (uri.queryParameters['id']?.trim().isNotEmpty ?? false)) {
    return true;
  }
  final String host = uri.host.toLowerCase();
  if (host == 'play.google.com' || host == 'www.play.google.com') {
    return uri.path.toLowerCase().contains('/store/apps/details') &&
        (uri.queryParameters['id']?.trim().isNotEmpty ?? false);
  }
  return false;
}

/// Whether [app] is tracked via the [GooglePlay] source.
bool isGooglePlayApp(App app) {
  if (app.overrideSource == 'GooglePlay') return true;
  if (app.additionalSettings['googlePlayLink'] == true) return true;
  return isGooglePlayUrl(app.url);
}

/// Extracts the Android package ID from a Google Play or `market://` URL.
String? extractGooglePlayPackageId(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String? id = uri.queryParameters['id']?.trim();
  if (id == null || id.isEmpty) return null;
  // Basic Android package name sanity check (letters, digits, dots, underscores).
  if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$').hasMatch(id)) {
    return null;
  }
  return id;
}

/// Parsed fields from a public Google Play Store listing HTML document.
class GooglePlayParsedListing {
  const GooglePlayParsedListing({
    required this.name,
    required this.author,
    this.iconUrl,
    this.version,
    this.releaseDate,
    this.changeLog,
  });

  final String name;
  final String author;
  final String? iconUrl;
  final String? version;
  final DateTime? releaseDate;
  final String? changeLog;
}

/// Parses a public Google Play listing HTML document for app name, author,
/// icon URL, store version, last-updated date, and What's New changelog.
GooglePlayParsedListing parseGooglePlayListingDocument(
  Document doc,
  String rawHtml,
  String packageId,
) {
  String? appName;
  String? author;
  String? iconUrl;
  String? version;
  DateTime? releaseDate;
  String? changeLog;

  // 1. JSON-LD SoftwareApplication metadata (very stable across Play updates).
  for (final element in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    final String text = element.text.trim();
    if (text.isEmpty) continue;
    try {
      final dynamic decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> &&
          decoded['@type'] == 'SoftwareApplication') {
        final String? ldName = (decoded['name'] as String?)?.trim();
        if (ldName != null && ldName.isNotEmpty) {
          appName ??= ldName;
        }
        final dynamic ldAuthor = decoded['author'];
        if (ldAuthor is Map && ldAuthor['name'] is String) {
          final String trimmedAuthor = (ldAuthor['name'] as String).trim();
          if (trimmedAuthor.isNotEmpty) {
            author ??= trimmedAuthor;
          }
        }
        final String? ldImage = (decoded['image'] as String?)?.trim();
        if (ldImage != null && ldImage.isNotEmpty) {
          iconUrl ??= ldImage;
        }
        final String? ldVer = (decoded['softwareVersion'] as String?)?.trim();
        if (ldVer != null && ldVer.isNotEmpty) {
          version ??= ldVer;
        }
      }
    } catch (_) {
      // Ignore malformed JSON-LD blocks.
    }
  }

  // 2. HTML / OpenGraph fallbacks for name, author, and icon.
  if (appName == null || appName.isEmpty) {
    final String? h1 = doc.querySelector('h1')?.text.trim();
    if (h1 != null && h1.isNotEmpty) {
      appName = h1;
    } else {
      final String? ogTitle = doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim();
      if (ogTitle != null && ogTitle.isNotEmpty) {
        appName = ogTitle.replaceFirst(
          RegExp(r'\s*[-–—]\s*Apps on Google Play$', caseSensitive: false),
          '',
        );
      }
    }
  }

  if (iconUrl == null || iconUrl.isEmpty) {
    iconUrl =
        doc
            .querySelector('meta[property="og:image"]')
            ?.attributes['content']
            ?.trim() ??
        doc.querySelector('img[alt="Icon image"]')?.attributes['src']?.trim();
  }

  if (author == null || author.isEmpty) {
    final String? devLinkText = doc
        .querySelector('a[href*="/store/apps/dev"], a[href*="/store/apps/developer"]')
        ?.text
        .trim();
    if (devLinkText != null && devLinkText.isNotEmpty) {
      author = devLinkText;
    }
  }

  // 3. Embedded AF_initDataCallback (ds:5) payload for version, updated date,
  //    and What's New changelog.
  final ({String? version, DateTime? releaseDate, String? changeLog})
  ds5 = _extractFromAfInitData(rawHtml);
  version ??= ds5.version;
  releaseDate ??= ds5.releaseDate;
  changeLog ??= ds5.changeLog;

  // 4. Fallback visible "Updated on <Month Day, Year>" text in HTML.
  releaseDate ??= _extractUpdatedOnDateFromHtml(rawHtml);

  // Upsize tiny Google CDN icon thumbnails (e.g. `=w48-h48` or `=s64`) to 256px.
  if (iconUrl != null && iconUrl.contains('googleusercontent.com')) {
    iconUrl = iconUrl.replaceFirst(
      RegExp(r'=(?:w\d+-h\d+|s\d+)[^&\s]*$'),
      '=s256',
    );
  }

  return GooglePlayParsedListing(
    name: (appName != null && appName.isNotEmpty) ? appName : packageId,
    author: (author != null && author.isNotEmpty) ? author : 'Google Play',
    iconUrl: (iconUrl != null && iconUrl.isNotEmpty) ? iconUrl : null,
    version: version?.trim(),
    releaseDate: releaseDate,
    changeLog: changeLog?.trim(),
  );
}

/// Convenience wrapper for tests and callers holding raw HTML.
GooglePlayParsedListing parseGooglePlayListingHtml(
  String rawHtml,
  String packageId,
) {
  return parseGooglePlayListingDocument(parse(rawHtml), rawHtml, packageId);
}

({String? version, DateTime? releaseDate, String? changeLog})
_extractFromAfInitData(String html) {
  String? version;
  DateTime? releaseDate;
  String? changeLog;

  final RegExp callbackRe = RegExp(
    r"AF_initDataCallback\(\{key:\s*'ds:5'[^}]*?data:(\[.*?\]),\s*sideChannel:",
    dotAll: true,
  );
  final RegExpMatch? match = callbackRe.firstMatch(html);
  if (match == null) {
    return (version: null, releaseDate: null, changeLog: null);
  }
  try {
    final dynamic data = jsonDecode(match.group(1)!);
    if (data is! List || data.length < 2 || data[1] is! List) {
      return (version: null, releaseDate: null, changeLog: null);
    }
    final List<dynamic> root = data[1] as List<dynamic>;
    if (root.length <= 2 || root[2] is! List) {
      return (version: null, releaseDate: null, changeLog: null);
    }
    final List<dynamic> appNode = root[2] as List<dynamic>;

    // Known ds:5 slots for version (`[140][0][0][0]` or `[140][0][0]`),
    // updated epoch (`[145][0][1][0]`), and changelog (`[144][1][1]`).
    final dynamic slot140 = _listAt(appNode, 140);
    final dynamic candidateVer =
        _nestedGet(slot140, const [0, 0, 0]) ??
        _nestedGet(slot140, const [0, 0]);
    if (candidateVer is String && candidateVer.trim().isNotEmpty) {
      version = candidateVer.trim();
    }

    final dynamic slot145 = _listAt(appNode, 145);
    final dynamic epochSeconds = _nestedGet(slot145, const [0, 1, 0]);
    if (epochSeconds is num && epochSeconds > 946684800) {
      releaseDate = DateTime.fromMillisecondsSinceEpoch(
        (epochSeconds * 1000).round(),
        isUtc: true,
      ).toLocal();
    } else {
      final dynamic dateText = _nestedGet(slot145, const [0, 0]);
      if (dateText is String) {
        releaseDate = _parsePlayDateString(dateText);
      }
    }

    final dynamic slot144 = _listAt(appNode, 144);
    final dynamic rawNotes = _nestedGet(slot144, const [1, 1]);
    if (rawNotes is String && rawNotes.trim().isNotEmpty) {
      changeLog = _cleanHtmlNotes(rawNotes);
    }
  } catch (_) {
    // Best-effort extraction only.
  }

  // Fallback regex on raw ds:5 block for `[[["1.2.3"]]]` / `"Varies with device"`
  // if Google shifted slot indices slightly.
  if (version == null) {
    final RegExp variesRe = RegExp(
      r'"(Varies with device)"',
      caseSensitive: false,
    );
    if (variesRe.hasMatch(match.group(1)!)) {
      version = kPlayStoreVariesWithDevice;
    }
  }

  return (version: version, releaseDate: releaseDate, changeLog: changeLog);
}

dynamic _listAt(List<dynamic> list, int index) {
  if (index < 0 || index >= list.length) return null;
  return list[index];
}

dynamic _nestedGet(dynamic node, List<int> path) {
  dynamic cur = node;
  for (final int idx in path) {
    if (cur is! List || idx < 0 || idx >= cur.length) return null;
    cur = cur[idx];
  }
  return cur;
}

String _cleanHtmlNotes(String raw) {
  final String withNewlines = raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n');
  final Document frag = parse(withNewlines);
  return (frag.body?.text ?? withNewlines).trim();
}

DateTime? _extractUpdatedOnDateFromHtml(String html) {
  final RegExp updatedRe = RegExp(
    r'Updated on\s*</div>\s*<div[^>]*>\s*([A-Za-z]{3,9}\s+\d{1,2},\s+\d{4})\s*</div>',
    caseSensitive: false,
  );
  final RegExpMatch? m = updatedRe.firstMatch(html);
  if (m == null) return null;
  return _parsePlayDateString(m.group(1)!);
}

DateTime? _parsePlayDateString(String text) {
  final RegExp re = RegExp(
    r'^([A-Za-z]{3,9})\s+(\d{1,2}),\s+(\d{4})$',
  );
  final RegExpMatch? m = re.firstMatch(text.trim());
  if (m == null) return null;
  const Map<String, int> months = <String, int>{
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };
  final int? month = months[m.group(1)!.toLowerCase()];
  final int? day = int.tryParse(m.group(2)!);
  final int? year = int.tryParse(m.group(3)!);
  if (month == null || day == null || year == null) return null;
  return DateTime(year, month, day);
}

class GooglePlay extends AppSource {
  GooglePlay() {
    name = 'Google Play';
    hosts = ['play.google.com'];
    enforceTrackOnly = true;
    inferAppIdEvenWhenTrackOnly = true;
    changeLogIfAnyIsMarkDown = false;
  }

  static const String _playUserAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  static const String _apkPureFallbackApiBase =
      'https://tapi.pureapk.com/v3/get_app_his_version?package_name';

  @override
  String sourceSpecificStandardizeURL(String url, {bool forSelection = false}) {
    final String? pkg = extractGooglePlayPackageId(url);
    if (pkg == null || !isGooglePlayUrl(url)) {
      throw InvalidURLError(name);
    }
    return 'https://play.google.com/store/apps/details?id=$pkg';
  }

  @override
  Future<String?> tryInferringAppId(
    String standardUrl, {
    Map<String, dynamic> additionalSettings = const {},
  }) async {
    return extractGooglePlayPackageId(standardUrl);
  }

  @override
  Future<Map<String, String>?> getRequestHeaders(
    Map<String, dynamic> additionalSettings,
    String url, {
    bool forAPKDownload = false,
  }) async {
    if (forAPKDownload) return null;
    return const <String, String>{
      'User-Agent': _playUserAgent,
      'Accept-Language': 'en-US,en;q=0.9',
    };
  }

  /// Best-effort fallback to APKPure's public version-history API when Google
  /// Play hides the version string behind `"Varies with device"`.
  Future<({String? version, DateTime? releaseDate})>
  _fetchVersionFromApkPureMirror(String packageId) async {
    try {
      final http.Response res = await http
          .get(
            Uri.parse('$_apkPureFallbackApiBase=$packageId&hl=en'),
            headers: const <String, String>{
              'Ual-Access-Businessid': 'projecta',
              'Ual-Access-ProjectA': '{"device_info":{"os_ver":"34"}}',
            },
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) {
        return (version: null, releaseDate: null);
      }
      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['version_list'] is! List) {
        return (version: null, releaseDate: null);
      }
      final List<dynamic> list = decoded['version_list'] as List<dynamic>;
      for (final dynamic item in list) {
        if (item is! Map) continue;
        final String v = (item['version_name'] as String? ?? '').trim();
        if (v.isNotEmpty && !isPlayStoreVariesWithDeviceVersion(v)) {
          DateTime? mirrorDate;
          final dynamic rawDate = item['update_date'];
          if (rawDate is String) {
            mirrorDate = DateTime.tryParse(rawDate);
          } else if (rawDate is num && rawDate > 946684800) {
            mirrorDate = DateTime.fromMillisecondsSinceEpoch(
              rawDate > 9999999999 ? rawDate.round() : (rawDate * 1000).round(),
              isUtc: true,
            ).toLocal();
          }
          return (version: v, releaseDate: mirrorDate);
        }
      }
    } catch (_) {
      // Silent best-effort fallback; Play Store entry still succeeds.
    }
    return (version: null, releaseDate: null);
  }

  @override
  Future<APKDetails> getLatestAPKDetails(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    try {
      final String? pkg = extractGooglePlayPackageId(standardUrl);
      if (pkg == null) {
        throw InvalidURLError(name);
      }
      final String fetchUrl =
          'https://play.google.com/store/apps/details?id=$pkg&hl=en&gl=US';
      final http.Response res = await sourceRequest(
        fetchUrl,
        additionalSettings,
      );
      ensureHttpSuccess(res);

      final Document doc = await parseHtmlOffIsolate(res.body);
      final GooglePlayParsedListing parsed = parseGooglePlayListingDocument(
        doc,
        res.body,
        pkg,
      );

      String effectiveVersion = parsed.version ?? '';
      DateTime? effectiveReleaseDate = parsed.releaseDate;

      if (effectiveVersion.isEmpty ||
          isPlayStoreVariesWithDeviceVersion(effectiveVersion)) {
        final ({String? version, DateTime? releaseDate}) mirror =
            await _fetchVersionFromApkPureMirror(pkg);
        if (mirror.version != null && mirror.version!.isNotEmpty) {
          effectiveVersion = mirror.version!;
          effectiveReleaseDate ??= mirror.releaseDate;
        } else {
          effectiveVersion = kPlayStoreVariesWithDevice;
        }
      }

      return APKDetails(
        effectiveVersion,
        getApkUrlsFromUrls(const <String>[]),
        AppNames(parsed.author, parsed.name),
        releaseDate: effectiveReleaseDate,
        changeLog: parsed.changeLog,
        iconUrl: parsed.iconUrl,
        appId: pkg,
      );
    } catch (e) {
      rethrowOrWrapError(e);
    }
  }

  @override
  App postProcessApp(App app) {
    final Map<String, dynamic> updated = Map<String, dynamic>.from(
      app.additionalSettings,
    );
    updated['trackOnly'] = true;
    updated['googlePlayLink'] = true;
    return app.copyWith(additionalSettings: updated);
  }
}
