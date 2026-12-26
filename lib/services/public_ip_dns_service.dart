import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

/// How the DNS resolver relates to the connection the public IP belongs to.
enum DnsPrivacyVerdict {
  /// Resolver is a well-known public/encrypted DNS, a VPN, or a different ISP.
  independentResolver,

  /// Resolver belongs to the same provider as the public IP.
  ispResolver,

  /// Not enough data to compare the two networks.
  unknown,
}

/// Why a lookup could not finish.
enum PublicIpDnsFailure {
  offline,
  timeout,
  generic,
}

/// Snapshot of the public addresses, provider, and DNS resolver.
class PublicIpDnsReport {
  const PublicIpDnsReport({
    this.ipv4,
    this.ipv6,
    this.isp,
    this.org,
    this.asn,
    this.city,
    this.region,
    this.country,
    this.timezone,
    this.dnsResolverIp,
    this.dnsResolverIsp,
    this.privacy = DnsPrivacyVerdict.unknown,
    this.failure,
  });

  final String? ipv4;
  final String? ipv6;
  final String? isp;
  final String? org;
  final String? asn;
  final String? city;
  final String? region;
  final String? country;
  final String? timezone;
  final String? dnsResolverIp;
  final String? dnsResolverIsp;
  final DnsPrivacyVerdict privacy;
  final PublicIpDnsFailure? failure;

  bool get hasAnyResult =>
      ipv4 != null ||
      ipv6 != null ||
      isp != null ||
      org != null ||
      dnsResolverIp != null;

  String get locationLabel {
    final parts = <String>[
      if (city != null && city!.isNotEmpty) city!,
      if (region != null && region!.isNotEmpty) region!,
      if (country != null && country!.isNotEmpty) country!,
    ];
    return parts.join(', ');
  }
}

/// Looks up the public IP, ISP, and DNS resolver through free endpoints.
class PublicIpDnsService {
  PublicIpDnsService({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 8),
    Random? random,
  })  : _httpClient = httpClient ?? http.Client(),
        _random = random ?? Random();

  static const _ipv4Endpoints = [
    'https://api4.ipify.org?format=json',
    'https://ipwho.is/',
  ];
  static const _ipv6Endpoint = 'https://api6.ipify.org?format=json';
  static const _ispEndpoints = [
    'https://ipwho.is/',
    'https://ipapi.co/json/',
  ];
  static const _dnsEndpoint = 'https://edns.ip-api.com/json';

  /// Well-known resolver addresses that indicate independent or encrypted DNS.
  static const wellKnownResolverIps = {
    '1.1.1.1',
    '1.0.0.1',
    '8.8.8.8',
    '8.8.4.4',
    '9.9.9.9',
    '149.112.112.112',
    '208.67.222.222',
    '208.67.220.220',
    '94.140.14.14',
    '94.140.15.15',
  };

  /// Substrings that identify public DNS, VPN, or encrypted-resolver networks.
  static const wellKnownResolverHints = [
    'cloudflare',
    'quad9',
    'google',
    'nextdns',
    'mullvad',
    'rethinkdns',
    'rethink',
    'opendns',
    'cisco umbrella',
    'adguard',
    'cleanbrowsing',
  ];

  final http.Client _httpClient;
  final Duration timeout;
  final Random _random;

  Future<PublicIpDnsReport> fetch() async {
    var sawTimeout = false;
    var sawOffline = false;

    Future<Map<String, dynamic>?> getJson(String url) async {
      try {
        final response = await _httpClient.get(Uri.parse(url)).timeout(timeout);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return null;
        }
        return decodeJsonMap(response.body);
      } on TimeoutException {
        sawTimeout = true;
        return null;
      } on SocketException {
        sawOffline = true;
        return null;
      } on http.ClientException {
        sawOffline = true;
        return null;
      } on FormatException {
        return null;
      }
    }

    final ipv4Future = _firstParsed(getJson, _ipv4Endpoints, parsePublicIp);
    final ipv6Future = getJson(_ipv6Endpoint).then(parsePublicIp);
    final ispFuture = _firstIsp(getJson);
    final dnsFuture = _lookupDns(getJson);

    final ipv4 = await ipv4Future;
    final ipv6 = await ipv6Future;
    final ispInfo = await ispFuture;
    final dns = await dnsFuture;

    final privacy = classifyDnsPrivacy(
      connectionIsp: ispInfo?.isp ?? ispInfo?.org,
      connectionOrg: ispInfo?.org,
      connectionAsn: ispInfo?.asn,
      resolverIp: dns?.ip,
      resolverIsp: dns?.isp,
    );

    PublicIpDnsFailure? failure;
    final report = PublicIpDnsReport(
      ipv4: ipv4 ?? ispInfo?.ip,
      ipv6: ipv6,
      isp: ispInfo?.isp,
      org: ispInfo?.org,
      asn: ispInfo?.asn,
      city: ispInfo?.city,
      region: ispInfo?.region,
      country: ispInfo?.country,
      timezone: ispInfo?.timezone,
      dnsResolverIp: dns?.ip,
      dnsResolverIsp: dns?.isp,
      privacy: privacy,
    );

    if (!report.hasAnyResult) {
      if (sawTimeout) {
        failure = PublicIpDnsFailure.timeout;
      } else if (sawOffline) {
        failure = PublicIpDnsFailure.offline;
      } else {
        failure = PublicIpDnsFailure.generic;
      }
    }

    return PublicIpDnsReport(
      ipv4: report.ipv4,
      ipv6: report.ipv6,
      isp: report.isp,
      org: report.org,
      asn: report.asn,
      city: report.city,
      region: report.region,
      country: report.country,
      timezone: report.timezone,
      dnsResolverIp: report.dnsResolverIp,
      dnsResolverIsp: report.dnsResolverIsp,
      privacy: report.privacy,
      failure: failure,
    );
  }

  Future<String?> _firstParsed(
    Future<Map<String, dynamic>?> Function(String url) getJson,
    List<String> urls,
    String? Function(Map<String, dynamic>? json) parse,
  ) async {
    for (final url in urls) {
      final value = parse(await getJson(url));
      if (value != null) return value;
    }
    return null;
  }

  Future<IspLookup?> _firstIsp(
    Future<Map<String, dynamic>?> Function(String url) getJson,
  ) async {
    for (final url in _ispEndpoints) {
      final parsed = parseIspInfo(await getJson(url), source: url);
      if (parsed != null) return parsed;
    }
    return null;
  }

  Future<DnsLookup?> _lookupDns(
    Future<Map<String, dynamic>?> Function(String url) getJson,
  ) async {
    final nonce = _random.nextInt(1 << 32).toRadixString(16);
    final randomized = parseDnsInfo(
      await getJson('https://$nonce.edns.ip-api.com/json'),
    );
    if (randomized != null) return randomized;
    return parseDnsInfo(await getJson(_dnsEndpoint));
  }
}

class IspLookup {
  const IspLookup({
    this.ip,
    this.isp,
    this.org,
    this.asn,
    this.city,
    this.region,
    this.country,
    this.timezone,
  });

  final String? ip;
  final String? isp;
  final String? org;
  final String? asn;
  final String? city;
  final String? region;
  final String? country;
  final String? timezone;
}

class DnsLookup {
  const DnsLookup({this.ip, this.isp});

  final String? ip;
  final String? isp;
}

/// Decodes a JSON object body. Arrays and invalid JSON return null.
Map<String, dynamic>? decodeJsonMap(String body) {
  final decoded = jsonDecode(body);
  if (decoded is Map<String, dynamic>) return decoded;
  if (decoded is Map) {
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
}

/// Reads an IP from ipify (`{"ip":"..."}`) or ipwho.is (`{"ip":"..."}`).
String? parsePublicIp(Map<String, dynamic>? json) {
  if (json == null) return null;
  if (json['success'] == false) return null;
  final ip = _asNonEmptyString(json['ip']) ?? _asNonEmptyString(json['query']);
  if (ip == null) return null;
  final parsed = InternetAddress.tryParse(ip);
  return parsed?.address;
}

/// Reads ISP, ASN, and location from ipwho.is or ipapi.co payloads.
IspLookup? parseIspInfo(Map<String, dynamic>? json, {String source = ''}) {
  if (json == null) return null;
  if (json['success'] == false || json['error'] == true) return null;

  if (source.contains('ipapi.co') || json.containsKey('country_name')) {
    final org = _asNonEmptyString(json['org']);
    return IspLookup(
      ip: parsePublicIp(json),
      isp: org,
      org: org,
      asn: _asNonEmptyString(json['asn']),
      city: _asNonEmptyString(json['city']),
      region: _asNonEmptyString(json['region']),
      country: _asNonEmptyString(json['country_name']) ??
          _asNonEmptyString(json['country']),
      timezone: _asNonEmptyString(json['timezone']),
    );
  }

  final connection = json['connection'];
  Map<String, dynamic>? connectionMap;
  if (connection is Map<String, dynamic>) {
    connectionMap = connection;
  } else if (connection is Map) {
    connectionMap =
        connection.map((key, value) => MapEntry(key.toString(), value));
  }

  final timezone = json['timezone'];
  String? timezoneId;
  if (timezone is Map) {
    timezoneId = _asNonEmptyString(timezone['id']);
  } else {
    timezoneId = _asNonEmptyString(timezone);
  }

  final asnValue = connectionMap?['asn'] ?? json['asn'];
  final info = IspLookup(
    ip: parsePublicIp(json),
    isp: _asNonEmptyString(connectionMap?['isp']) ??
        _asNonEmptyString(json['isp']),
    org: _asNonEmptyString(connectionMap?['org']) ??
        _asNonEmptyString(json['org']),
    asn: _formatAsn(asnValue),
    city: _asNonEmptyString(json['city']),
    region: _asNonEmptyString(json['region']),
    country: _asNonEmptyString(json['country']),
    timezone: timezoneId,
  );

  if (info.ip == null &&
      info.isp == null &&
      info.org == null &&
      info.asn == null) {
    return null;
  }
  return info;
}

/// Reads the resolver IP and provider from `edns.ip-api.com`.
DnsLookup? parseDnsInfo(Map<String, dynamic>? json) {
  if (json == null) return null;
  final dns = json['dns'];
  Map<String, dynamic>? dnsMap;
  if (dns is Map<String, dynamic>) {
    dnsMap = dns;
  } else if (dns is Map) {
    dnsMap = dns.map((key, value) => MapEntry(key.toString(), value));
  }
  if (dnsMap == null) return null;

  final ip = parsePublicIp(dnsMap);
  final geo = _asNonEmptyString(dnsMap['geo']);
  final isp = _ispFromGeo(geo) ?? geo;
  if (ip == null && isp == null) return null;
  return DnsLookup(ip: ip, isp: isp);
}

/// Classifies whether DNS is independent of the connection provider.
DnsPrivacyVerdict classifyDnsPrivacy({
  String? connectionIsp,
  String? connectionOrg,
  String? connectionAsn,
  String? resolverIp,
  String? resolverIsp,
}) {
  if (resolverIp == null && (resolverIsp == null || resolverIsp.isEmpty)) {
    return DnsPrivacyVerdict.unknown;
  }

  if (isWellKnownIndependentResolver(ip: resolverIp, isp: resolverIsp)) {
    return DnsPrivacyVerdict.independentResolver;
  }

  final connectionNames = [
    connectionIsp,
    connectionOrg,
    connectionAsn,
  ].whereType<String>().map(normalizeNetworkName).where((s) => s.isNotEmpty);

  final resolverName = normalizeNetworkName(resolverIsp ?? '');
  if (connectionNames.isEmpty || resolverName.isEmpty) {
    return DnsPrivacyVerdict.unknown;
  }

  for (final name in connectionNames) {
    if (name == resolverName ||
        name.contains(resolverName) ||
        resolverName.contains(name)) {
      return DnsPrivacyVerdict.ispResolver;
    }
  }
  return DnsPrivacyVerdict.independentResolver;
}

bool isWellKnownIndependentResolver({String? ip, String? isp}) {
  if (ip != null && PublicIpDnsService.wellKnownResolverIps.contains(ip)) {
    return true;
  }
  final haystack = normalizeNetworkName('${isp ?? ''} ${ip ?? ''}');
  for (final hint in PublicIpDnsService.wellKnownResolverHints) {
    if (haystack.contains(hint)) return true;
  }
  return false;
}

String normalizeNetworkName(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\b(as|asn|inc|llc|ltd|sa|the)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String? _ispFromGeo(String? geo) {
  if (geo == null) return null;
  final separator = geo.indexOf(' - ');
  if (separator == -1 || separator + 3 >= geo.length) return geo;
  return geo.substring(separator + 3).trim();
}

String? _formatAsn(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  if (text.toUpperCase().startsWith('AS')) return text.toUpperCase();
  return 'AS$text';
}

String? _asNonEmptyString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
