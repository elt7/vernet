import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vernet/l10n/app_localizations.dart';
import 'package:vernet/services/public_ip_dns_service.dart';
import 'package:vernet/ui/adaptive/adaptive_circular_progress_bar.dart';
import 'package:vernet/ui/adaptive/shell_chrome.dart';
import 'package:vernet/ui/semantic_colors.dart';
import 'package:vernet/utils/localization.dart';
import 'package:vernet/values/keys.dart';

class PublicIpDnsPage extends StatefulWidget {
  const PublicIpDnsPage({super.key, this.service});

  final PublicIpDnsService? service;

  @override
  State<PublicIpDnsPage> createState() => _PublicIpDnsPageState();
}

class _PublicIpDnsPageState extends State<PublicIpDnsPage> {
  late final PublicIpDnsService _service;
  PublicIpDnsReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? PublicIpDnsService();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
    });
    final report = await _service.fetch();
    if (!mounted) return;
    setState(() {
      _report = report;
      _loading = false;
    });
  }

  Future<void> _copySummary() async {
    final report = _report;
    if (report == null || !report.hasAnyResult) return;
    final text = buildPublicIpDnsSummary(context.l10n, report);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.publicIpDnsCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: ShellChrome.inShell(context)
          ? null
          : AppBar(title: Text(l10n.publicIpDnsTitle)),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(l10n.publicIpDnsSubtitle),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: WidgetKey.publicIpDnsRefreshButton.key,
                    onPressed: _loading ? null : _refresh,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.publicIpDnsRefresh),
                  ),
                  OutlinedButton.icon(
                    key: WidgetKey.publicIpDnsCopyButton.key,
                    onPressed: !_loading && (_report?.hasAnyResult ?? false)
                        ? _copySummary
                        : null,
                    icon: const Icon(Icons.copy),
                    label: Text(l10n.publicIpDnsCopySummary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    children: [
                      const AdaptiveCircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(l10n.publicIpDnsLoading),
                    ],
                  ),
                )
              else
                ..._buildResults(context),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildResults(BuildContext context) {
    final l10n = context.l10n;
    final report = _report;
    if (report == null) {
      return [
        Text(
          l10n.publicIpDnsErrorGeneric,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ];
    }

    if (!report.hasAnyResult) {
      return [
        Text(
          _failureText(l10n, report.failure),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ];
    }

    final unavailable = l10n.publicIpDnsNotAvailable;
    return [
      _InfoCard(
        title: l10n.publicIpDnsConnectionTitle,
        icon: Icons.public,
        rows: [
          (l10n.publicIpDnsPublicIpv4, report.ipv4 ?? unavailable),
          (l10n.publicIpDnsPublicIpv6, report.ipv6 ?? unavailable),
          (l10n.publicIpDnsIsp, report.isp ?? unavailable),
          (l10n.publicIpDnsOrg, report.org ?? unavailable),
          (l10n.publicIpDnsAsn, report.asn ?? unavailable),
          (
            l10n.publicIpDnsLocation,
            report.locationLabel.isEmpty ? unavailable : report.locationLabel
          ),
          (l10n.publicIpDnsTimezone, report.timezone ?? unavailable),
        ],
      ),
      const SizedBox(height: 12),
      _InfoCard(
        title: l10n.publicIpDnsResolverTitle,
        icon: Icons.dns_outlined,
        rows: [
          (l10n.publicIpDnsResolverIp, report.dnsResolverIp ?? unavailable),
          (l10n.publicIpDnsResolverIsp, report.dnsResolverIsp ?? unavailable),
        ],
      ),
      const SizedBox(height: 12),
      _PrivacyCard(verdict: report.privacy),
    ];
  }

  String _failureText(AppLocalizations l10n, PublicIpDnsFailure? failure) {
    return switch (failure) {
      PublicIpDnsFailure.offline => l10n.publicIpDnsErrorOffline,
      PublicIpDnsFailure.timeout => l10n.publicIpDnsErrorTimeout,
      _ => l10n.publicIpDnsErrorGeneric,
    };
  }
}

/// Plain-text report copied by [PublicIpDnsPage].
String buildPublicIpDnsSummary(
    AppLocalizations l10n, PublicIpDnsReport report) {
  final unavailable = l10n.publicIpDnsNotAvailable;
  final buffer = StringBuffer()
    ..writeln(l10n.publicIpDnsTitle)
    ..writeln('${l10n.publicIpDnsPublicIpv4}: ${report.ipv4 ?? unavailable}')
    ..writeln('${l10n.publicIpDnsPublicIpv6}: ${report.ipv6 ?? unavailable}')
    ..writeln('${l10n.publicIpDnsIsp}: ${report.isp ?? unavailable}')
    ..writeln('${l10n.publicIpDnsOrg}: ${report.org ?? unavailable}')
    ..writeln('${l10n.publicIpDnsAsn}: ${report.asn ?? unavailable}')
    ..writeln(
      '${l10n.publicIpDnsLocation}: ${report.locationLabel.isEmpty ? unavailable : report.locationLabel}',
    )
    ..writeln('${l10n.publicIpDnsTimezone}: ${report.timezone ?? unavailable}')
    ..writeln(
      '${l10n.publicIpDnsResolverIp}: ${report.dnsResolverIp ?? unavailable}',
    )
    ..writeln(
      '${l10n.publicIpDnsResolverIsp}: ${report.dnsResolverIsp ?? unavailable}',
    )
    ..writeln(_privacyText(l10n, report.privacy));
  return buffer.toString().trim();
}

String _privacyText(AppLocalizations l10n, DnsPrivacyVerdict verdict) {
  return switch (verdict) {
    DnsPrivacyVerdict.independentResolver => l10n.publicIpDnsPrivacyIndependent,
    DnsPrivacyVerdict.ispResolver => l10n.publicIpDnsPrivacyIsp,
    DnsPrivacyVerdict.unknown => l10n.publicIpDnsPrivacyUnknown,
  };
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.icon,
    required this.rows,
  });

  final String title;
  final IconData icon;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const Divider(),
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(row.$1),
                subtitle: SelectableText(row.$2),
              ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({required this.verdict});

  final DnsPrivacyVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final Color accent;
    final IconData icon;
    switch (verdict) {
      case DnsPrivacyVerdict.independentResolver:
        accent = colors.success;
        icon = Icons.verified_user_outlined;
      case DnsPrivacyVerdict.ispResolver:
        accent = colors.warning;
        icon = Icons.warning_amber_outlined;
      case DnsPrivacyVerdict.unknown:
        accent = colors.onSurfaceVariant;
        icon = Icons.help_outline;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.publicIpDnsPrivacyTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_privacyText(l10n, verdict)),
          ],
        ),
      ),
    );
  }
}
