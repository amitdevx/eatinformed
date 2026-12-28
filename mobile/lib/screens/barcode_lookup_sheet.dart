import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/public_product_lookup.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/ui_kit.dart';

void showBarcodeLookup(BuildContext context) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _BarcodeLookupSheet(),
  );
}

class _BarcodeLookupSheet extends StatefulWidget {
  const _BarcodeLookupSheet();

  @override
  State<_BarcodeLookupSheet> createState() => _BarcodeLookupSheetState();
}

class _BarcodeLookupSheetState extends State<_BarcodeLookupSheet> {
  final _controller = TextEditingController();
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _product;
  int _request = 0;

  @override
  void dispose() {
    _request++;
    _controller.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _product = null;
    });
    try {
      final product = await PublicProductLookup.instance.lookup(_controller.text);
      if (!mounted || request != _request) return;
      setState(() => _product = product);
    } on PublicProductLookupException catch (error) {
      if (mounted && request == _request) setState(() => _error = error.message);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  String _string(String key, {String fallback = ''}) =>
      _product?[key] is String ? _product![key] as String : fallback;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final name = _string('name', fallback: 'Name not listed');
    final brand = _string('brand');
    final quantity = _string('quantity');
    return AppSheet(children: [
      const SheetTitle('Look up a barcode', subtitle: 'Public reference data. No account or allergy profile is sent.'),
      const SizedBox(height: 16),
      TextField(
        controller: _controller,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.search,
        maxLength: 14,
        enabled: !_loading,
        onSubmitted: (_) => _lookup(),
        decoration: const InputDecoration(
          labelText: 'Product barcode',
          hintText: '8, 12, 13, or 14 digits',
          counterText: '',
        ),
      ),
      const SizedBox(height: 10),
      PrimaryButton(
        label: _loading ? 'LOOKING UP…' : 'LOOK UP',
        iconData: _loading ? PhosphorIconsRegular.hourglass : PhosphorIconsRegular.magnifyingGlass,
        height: AppSpacing.buttonMinHeight,
        onTap: _loading ? null : _lookup,
      ),
      if (_error != null) ...[
        const SizedBox(height: 14),
        Semantics(
          liveRegion: true,
          child: Text(_error!, style: AppTheme.body(13, color: gc.danger)),
        ),
      ],
      if (_product != null) ...[
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(18), border: Border.all(color: gc.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: AppTheme.title(20, color: gc.text)),
            if (brand.isNotEmpty || quantity.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text([brand, quantity].where((value) => value.isNotEmpty).join(' · '), style: AppTheme.body(12, color: gc.textSecondary)),
              ),
            if (_string('ingredients').isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('Listed ingredients', style: AppTheme.f(12, color: gc.text)),
              const SizedBox(height: 4),
              Text(_string('ingredients'), style: AppTheme.body(12, color: gc.textSecondary)),
            ],
            const SizedBox(height: 12),
            Text('Open Food Facts reference · verify the physical package.', style: AppTheme.body(11, color: gc.textSecondary)),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      Text('Reference entries may be incomplete or outdated.', textAlign: TextAlign.center, style: AppTheme.body(11, color: gc.textSecondary)),
    ]);
  }
}
