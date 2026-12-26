import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vernet/pages/public_ip_dns_page.dart';
import 'package:vernet/services/public_ip_dns_service.dart';
import 'package:vernet/values/keys.dart';

import '../helpers/test_helpers.dart';

class _FakePublicIpDnsService extends PublicIpDnsService {
  _FakePublicIpDnsService(this.report);

  final PublicIpDnsReport report;
  int calls = 0;

  @override
  Future<PublicIpDnsReport> fetch() async {
    calls += 1;
    return report;
  }
}

void main() {
  final l10n = l10nEn();

  const success = PublicIpDnsReport(
    ipv4: '203.0.113.10',
    ipv6: '2001:db8::10',
    isp: 'Claro Brasil',
    org: 'Claro NXT',
    asn: 'AS28573',
    city: 'Campinas',
    region: 'Sao Paulo',
    country: 'Brazil',
    timezone: 'America/Sao_Paulo',
    dnsResolverIp: '1.1.1.1',
    dnsResolverIsp: 'Cloudflare, Inc.',
    privacy: DnsPrivacyVerdict.independentResolver,
  );

  Future<void> pumpPage(
    WidgetTester tester,
    PublicIpDnsService service, {
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrapWithLocalizations(
        locale: locale,
        child: PublicIpDnsPage(service: service),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the public IP, ISP, resolver, and privacy verdict',
      (tester) async {
    await pumpPage(tester, _FakePublicIpDnsService(success));

    expect(find.text('203.0.113.10'), findsOneWidget);
    expect(find.text('2001:db8::10'), findsOneWidget);
    expect(find.text('Claro Brasil'), findsOneWidget);
    expect(find.text('1.1.1.1'), findsOneWidget);
    expect(find.text(l10n.publicIpDnsPrivacyIndependent), findsOneWidget);
    expect(find.text(l10n.publicIpDnsRefresh), findsOneWidget);
    expect(find.text(l10n.publicIpDnsCopySummary), findsOneWidget);
  });

  testWidgets('shows Not available when IPv6 is missing', (tester) async {
    await pumpPage(
      tester,
      _FakePublicIpDnsService(
        const PublicIpDnsReport(
          ipv4: '203.0.113.10',
          isp: 'Claro Brasil',
          privacy: DnsPrivacyVerdict.ispResolver,
        ),
      ),
    );

    expect(find.text(l10n.publicIpDnsNotAvailable), findsWidgets);
    expect(find.text(l10n.publicIpDnsPrivacyIsp), findsOneWidget);
  });

  testWidgets('shows an offline error and can retry', (tester) async {
    final service = _FakePublicIpDnsService(
      const PublicIpDnsReport(failure: PublicIpDnsFailure.offline),
    );
    await pumpPage(tester, service);

    expect(find.text(l10n.publicIpDnsErrorOffline), findsOneWidget);

    await tester.tap(find.byKey(WidgetKey.publicIpDnsRefreshButton.key));
    await tester.pumpAndSettle();
    expect(service.calls, 2);
  });

  testWidgets('copies a plain-text summary', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await pumpPage(tester, _FakePublicIpDnsService(success));

    await tester.tap(find.byKey(WidgetKey.publicIpDnsCopyButton.key));
    await tester.pumpAndSettle();

    expect(find.text(l10n.publicIpDnsCopied), findsOneWidget);
  });

  testWidgets('renders Portuguese copy for the pt locale', (tester) async {
    await pumpPage(
      tester,
      _FakePublicIpDnsService(success),
      locale: const Locale('pt'),
    );

    expect(find.text('Testar novamente'), findsOneWidget);
    expect(find.text('Copiar resumo'), findsOneWidget);
    expect(find.text('Não disponível'), findsNothing);
  });
}
