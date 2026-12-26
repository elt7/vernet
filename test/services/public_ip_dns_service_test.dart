import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vernet/services/public_ip_dns_service.dart';

void main() {
  group('parsePublicIp', () {
    test('reads an ipify payload', () {
      expect(
        parsePublicIp(decodeJsonMap('{"ip":"203.0.113.10"}')),
        '203.0.113.10',
      );
    });

    test('reads an ipwho.is payload and rejects a failed lookup', () {
      expect(
        parsePublicIp({
          'ip': '2001:db8::1',
          'success': true,
        }),
        '2001:db8::1',
      );
      expect(parsePublicIp({'success': false, 'ip': '203.0.113.10'}), isNull);
    });
  });

  group('parseIspInfo', () {
    test('reads ipwho.is connection, location, and timezone fields', () {
      final info = parseIspInfo({
        'ip': '203.0.113.10',
        'success': true,
        'city': 'Campinas',
        'region': 'Sao Paulo',
        'country': 'Brazil',
        'connection': {
          'asn': 28573,
          'org': 'Claro NXT',
          'isp': 'Claro Brasil',
        },
        'timezone': {'id': 'America/Sao_Paulo'},
      });

      expect(info, isNotNull);
      expect(info!.ip, '203.0.113.10');
      expect(info.isp, 'Claro Brasil');
      expect(info.org, 'Claro NXT');
      expect(info.asn, 'AS28573');
      expect(info.city, 'Campinas');
      expect(info.region, 'Sao Paulo');
      expect(info.country, 'Brazil');
      expect(info.timezone, 'America/Sao_Paulo');
    });

    test('reads the ipapi.co fallback payload', () {
      final info = parseIspInfo(
        {
          'ip': '203.0.113.10',
          'city': 'Campinas',
          'region': 'Sao Paulo',
          'country_name': 'Brazil',
          'org': 'Claro Brasil',
          'asn': 'AS28573',
          'timezone': 'America/Sao_Paulo',
        },
        source: 'https://ipapi.co/json/',
      );

      expect(info!.isp, 'Claro Brasil');
      expect(info.asn, 'AS28573');
      expect(info.country, 'Brazil');
    });
  });

  group('parseDnsInfo', () {
    test('reads the resolver IP and provider from edns.ip-api.com', () {
      final dns = parseDnsInfo({
        'dns': {
          'ip': '1.1.1.1',
          'geo': 'United States - Cloudflare, Inc.',
        },
      });

      expect(dns!.ip, '1.1.1.1');
      expect(dns.isp, 'Cloudflare, Inc.');
    });
  });

  group('classifyDnsPrivacy', () {
    test('treats Cloudflare DNS as an independent resolver', () {
      expect(
        classifyDnsPrivacy(
          connectionIsp: 'Claro Brasil',
          resolverIp: '1.1.1.1',
          resolverIsp: 'Cloudflare, Inc.',
        ),
        DnsPrivacyVerdict.independentResolver,
      );
    });

    test(
        'treats Quad9, Google, NextDNS, Mullvad, and RethinkDNS as independent',
        () {
      for (final entry in {
        '9.9.9.9': 'Quad9',
        '8.8.8.8': 'Google LLC',
        '45.90.28.0': 'NextDNS Inc',
        '193.32.127.1': 'Mullvad VPN',
        '76.76.2.0': 'RethinkDNS',
      }.entries) {
        expect(
          classifyDnsPrivacy(
            connectionIsp: 'Example ISP',
            resolverIp: entry.key,
            resolverIsp: entry.value,
          ),
          DnsPrivacyVerdict.independentResolver,
          reason: entry.value,
        );
      }
    });

    test('flags DNS answered by the connection ISP', () {
      expect(
        classifyDnsPrivacy(
          connectionIsp: 'Claro Brasil',
          connectionOrg: 'Claro NXT Telecomunicacoes',
          resolverIp: '200.175.89.139',
          resolverIsp: 'Claro Brasil',
        ),
        DnsPrivacyVerdict.ispResolver,
      );
    });

    test('treats a different resolver ISP as independent', () {
      expect(
        classifyDnsPrivacy(
          connectionIsp: 'Claro Brasil',
          resolverIp: '208.67.222.222',
          resolverIsp: 'Cisco OpenDNS',
        ),
        DnsPrivacyVerdict.independentResolver,
      );
    });

    test('returns unknown when the resolver could not be read', () {
      expect(
        classifyDnsPrivacy(connectionIsp: 'Claro Brasil'),
        DnsPrivacyVerdict.unknown,
      );
    });
  });

  group('PublicIpDnsService.fetch', () {
    test('combines IPv4, IPv6, ISP, and DNS answers', () async {
      final client = MockClient((request) async {
        final url = request.url.toString();
        if (url.startsWith('https://api4.ipify.org')) {
          return http.Response(jsonEncode({'ip': '203.0.113.10'}), 200);
        }
        if (url.startsWith('https://api6.ipify.org')) {
          return http.Response(jsonEncode({'ip': '2001:db8::10'}), 200);
        }
        if (url.startsWith('https://ipwho.is')) {
          return http.Response(
            jsonEncode({
              'ip': '203.0.113.10',
              'success': true,
              'city': 'Campinas',
              'region': 'Sao Paulo',
              'country': 'Brazil',
              'connection': {
                'asn': 28573,
                'org': 'Claro NXT',
                'isp': 'Claro Brasil',
              },
              'timezone': {'id': 'America/Sao_Paulo'},
            }),
            200,
          );
        }
        if (url.contains('edns.ip-api.com')) {
          return http.Response(
            jsonEncode({
              'dns': {
                'ip': '1.1.1.1',
                'geo': 'United States - Cloudflare, Inc.',
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final report = await PublicIpDnsService(httpClient: client).fetch();

      expect(report.ipv4, '203.0.113.10');
      expect(report.ipv6, '2001:db8::10');
      expect(report.isp, 'Claro Brasil');
      expect(report.asn, 'AS28573');
      expect(report.dnsResolverIp, '1.1.1.1');
      expect(report.privacy, DnsPrivacyVerdict.independentResolver);
      expect(report.failure, isNull);
    });

    test('falls back when the primary IPv4 and ISP endpoints fail', () async {
      final client = MockClient((request) async {
        final url = request.url.toString();
        if (url.startsWith('https://api4.ipify.org') ||
            url.startsWith('https://ipwho.is')) {
          return http.Response('nope', 503);
        }
        if (url.startsWith('https://api6.ipify.org')) {
          return http.Response('no ipv6', 500);
        }
        if (url.startsWith('https://ipapi.co')) {
          return http.Response(
            jsonEncode({
              'ip': '198.51.100.20',
              'city': 'Lisbon',
              'region': 'Lisbon',
              'country_name': 'Portugal',
              'org': 'Example ISP',
              'asn': 'AS123',
              'timezone': 'Europe/Lisbon',
            }),
            200,
          );
        }
        if (url.contains('edns.ip-api.com')) {
          return http.Response(
            jsonEncode({
              'dns': {'ip': '198.51.100.53', 'geo': 'Portugal - Example ISP'},
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final report = await PublicIpDnsService(httpClient: client).fetch();

      expect(report.ipv4, '198.51.100.20');
      expect(report.ipv6, isNull);
      expect(report.isp, 'Example ISP');
      expect(report.privacy, DnsPrivacyVerdict.ispResolver);
    });

    test('reports offline when every lookup fails with a socket error',
        () async {
      final client = MockClient((request) {
        throw const SocketException('offline');
      });

      final report = await PublicIpDnsService(httpClient: client).fetch();

      expect(report.hasAnyResult, isFalse);
      expect(report.failure, PublicIpDnsFailure.offline);
    });
  });
}
