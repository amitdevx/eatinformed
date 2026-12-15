import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_shell.dart';
import '../l10n/l10n.dart';
import '../services/eatinformed_urls.dart';
import '../services/catalog_lookup.dart';
import '../services/connectivity_diagnostics.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/glass.dart';
import '../widgets/ui_kit.dart';

const kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: '2.3.5+148');
const kAppBuild = String.fromEnvironment('GIT_COMMIT', defaultValue: 'local build');
const _kAuthor = 'EatInformed Team';
const _kAuthorUrl = EatInformedUrls.website;
const _kSupportEmail = 'mailto:support@eatinformed.com';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: riseAll(_content(gc)));
    }
    return RiseScope(
      id: 'about',
      once: false,
      child: SheetPage(
        title: t.about,
        eyebrow: 'EATINFORMED',
        onBack: appSettings.backFromAbout,
        children: [
          ...riseAll(_content(gc)),
          SizedBox(height: AppShell.contentBottomInset(context)),
        ],
      ),
    );
  }

  List<Widget> _content(AppColors gc) => [
    _hero(gc),
    const SizedBox(height: 20),
    const SizedBox(height: 18),
    _sectionLabel(gc, t.whatsInside),
    const SizedBox(height: 8),
    _group(gc, [
      (
        PhosphorIconsRegular.leaf,
        'Ingredient reference',
        'Search label codes and categories, with optional downloaded catalog references.',
      ),
      (
        PhosphorIconsRegular.calculator,
        'Food label analysis',
        'Capture or select a label photo for the analysis mode selected in Settings.',
      ),
      (
        PhosphorIconsRegular.shieldCheck,
        'Check the original label',
        'Automated analysis can miss information and does not establish allergen safety.',
      ),
    ]),
    _catalogCredit(gc),
    const SizedBox(height: 16),
    Builder(builder: (context) => OptionGroup([
      OptionItem('Connection diagnostics', icon: PhosphorIconsRegular.wifiHigh,
        detail: 'Check this device only when you choose to run the probes.',
        onTap: () => showAppSheet<void>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          builder: (_) => const _ConnectionDiagnosticsSheet(),
        ),
      ),
    ])),
    const SizedBox(height: 22),
    Text(
      'EatInformed — The 5-Second Grocery Aisle Decision',
      textAlign: TextAlign.center,
      style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textTertiary, height: 1.6),
    ),
    const SizedBox(height: 20),
    Text(
      'Based on GymMane by InlitX',
      textAlign: TextAlign.center,
      style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textTertiary),
    ),
    const SizedBox(height: 16),
    _credits(gc),
  ];

  Future<({String version, String attribution})?> _installedCatalogCredit() async {
    final release = await CatalogLookup.instance.installedRelease;
    if (release == null) return null;
    final attribution = await CatalogLookup.instance.attribution;
    if (attribution == null || attribution.trim().isEmpty) return null;
    return (version: release.version, attribution: attribution.trim());
  }

  Widget _catalogCredit(AppColors gc) => FutureBuilder<({String version, String attribution})?>(
    future: _installedCatalogCredit(),
    builder: (context, snapshot) {
      final credit = snapshot.data;
      if (credit == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _sectionLabel(gc, 'Offline catalog · ${credit.version}'),
          const SizedBox(height: 8),
          Text(credit.attribution, style: AppTheme.f(12, color: gc.textSecondary, height: 1.5)),
        ]),
      );
    },
  );

  Widget _sectionLabel(AppColors gc, String label) => Text(
    label.toUpperCase(),
    style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4),
  );

  Widget _hero(AppColors gc) {
    return Container(
      height: 178,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(22)),
      child: Stack(
        children: [
          Positioned(
            left: -46,
            bottom: -56,
            child: Container(
              width: 162,
              height: 162,
              decoration: BoxDecoration(color: gc.accentSoft, shape: BoxShape.circle),
            ),
          ),
          Positioned(
            left: 128,
            top: -42,
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: gc.emberSoft, shape: BoxShape.circle),
            ),
          ),
            Positioned(
              right: 12,
              top: 18,
              bottom: 18,
              child: Image.asset('assets/img/eatinformed_logo.png', color: gc.text, fit: BoxFit.fitHeight),
            ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'EatInformed',
                  style: AppTheme.f(33, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.5),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(100)),
                  child: Text(
                    t.version(kAppVersion),
                    style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.textSecondary),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Build $kAppBuild',
                  style: AppTheme.f(10.5, weight: FontWeight.w500, color: gc.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(AppColors gc, List<(IconData, String, String)> rows) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          for (int i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              decoration: BoxDecoration(
                border: i < rows.length - 1
                    ? Border(bottom: BorderSide(color: gc.border.withValues(alpha: 0.6)))
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 14),
                    child: SizedBox(width: 22, child: Icon(rows[i].$1, size: 19, color: gc.textSecondary)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rows[i].$2,
                          style: AppTheme.f(14.5, weight: FontWeight.w600, color: gc.text),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          rows[i].$3,
                          style: AppTheme.f(
                            12.5,
                            weight: FontWeight.w500,
                            color: gc.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _credits(AppColors gc) {
    final rows = <(IconData, String, String, String, Color?)>[
      (PhosphorIconsFill.heart, 'Made with care by', _kAuthor, _kAuthorUrl, gc.accent),
      (PhosphorIconsRegular.globe, 'Official Website', EatInformedUrls.host, _kAuthorUrl, null),
      (
        PhosphorIconsRegular.envelopeSimple,
        'Support & Inquiries',
        'support@eatinformed.com',
        _kSupportEmail,
        null,
      ),
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          for (int i = 0; i < rows.length; i++)
            Semantics(
              button: true,
              link: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _open(rows[i].$4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    border: i < rows.length - 1
                        ? Border(bottom: BorderSide(color: gc.border.withValues(alpha: 0.6)))
                        : null,
                  ),
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 14),
                        child: SizedBox(
                          width: 22,
                          child: Icon(rows[i].$1, size: 19, color: rows[i].$5 ?? gc.textSecondary),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rows[i].$2.toUpperCase(),
                              style: AppTheme.f(
                                10,
                                weight: FontWeight.w700,
                                color: gc.textTertiary,
                                letterSpacing: 1.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              rows[i].$3,
                              style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.text),
                            ),
                          ],
                        ),
                      ),
                      Icon(PhosphorIconsRegular.arrowUpRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

class _ConnectionDiagnosticsSheet extends StatefulWidget {
  const _ConnectionDiagnosticsSheet();

  @override
  State<_ConnectionDiagnosticsSheet> createState() => _ConnectionDiagnosticsSheetState();
}

class _ConnectionDiagnosticsSheetState extends State<_ConnectionDiagnosticsSheet> {
  late final Future<Map<String, Object?>> _package = ConnectivityDiagnostics.packageInfo();
  Future<List<({String label, String host, String result})>>? _probe;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AppSheet(children: [
      const SheetTitle('Connection diagnostics',
        subtitle: 'Run on this device. Results show stages and status codes only; no account data or addresses.'),
      const SizedBox(height: 18),
      FutureBuilder<Map<String, Object?>>(
        future: _package,
        builder: (context, snapshot) {
          final info = snapshot.data;
          if (info == null) return Text('Reading package details…', style: AppTheme.f(12, color: gc.textSecondary));
          return OptionGroup([
            OptionItem('Installed package', onTap: () {},
              detail: 'Version ${info['versionName'] ?? 'unknown'} (${info['versionCode'] ?? 'unknown'}) · INTERNET ${info['internetPermission'] == true ? 'granted' : 'unavailable'}'),
            OptionItem('Signing certificate SHA-256', onTap: () {},
              detail: info['signingSha256']?.toString() ?? 'Unavailable'),
          ]);
        },
      ),
      const SizedBox(height: 16),
      PrimaryButton(label: _probe == null ? 'Run network checks' : 'Run checks again',
        onTap: () => setState(() => _probe = ConnectivityDiagnostics.probe())),
      if (_probe != null) ...[
        const SizedBox(height: 16),
        FutureBuilder<List<({String label, String host, String result})>>(
          future: _probe,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Checks could not complete.',
                  style: AppTheme.f(12, color: gc.textSecondary));
            }
            final rows = snapshot.data;
            if (rows == null) {
              return Text('Checking DNS, TLS and HTTP…',
                  style: AppTheme.f(12, color: gc.textSecondary));
            }
            return OptionGroup([
              for (final row in rows)
                OptionItem(row.label, onTap: () {},
                  detail: '${row.host} · ${row.result}'),
            ]);
          },
        ),
      ],
    ]);
  }
}
