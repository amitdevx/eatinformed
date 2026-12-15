import 'label_vision.dart';

/// Conservative geometry parser. It retains printed values and refuses to assign a basis
/// when the OCR did not observe one. ParsedLabelDetails performs unit interpretation.
class LocalNutritionParser {
  const LocalNutritionParser._();

  static final _basis = RegExp(
    r'\b(?:per|every|each)\s*(?:100\s*(?:g|ml)|serv(?:ing|e)|portion|pack(?:et)?)\b',
    caseSensitive: false,
  );
  static final _nutrient = RegExp(
    r'^\s*(?:of which\s+)?(energy|calories|(?:total\s+)?fat|(?:saturated|trans)\s+fat(?:ty acids)?|saturates|(?:total\s+)?carbohydrates?|carbs|(?:total\s+|added\s+)?sugars?|(?:dietary\s+)?fib(?:re|er)|protein|salt|sodium|cholesterol|iron|calcium|potassium|vitamin\s+[a-z]\d*)\b\s*[:\-]?\s*',
    caseSensitive: false,
  );
  static const _units = r'kcal|kj|mg|µg|μg|mcg|g';
  static final _rowUnit = RegExp(r'^\(\s*(' + _units + r')\s*\)\s*', caseSensitive: false);
  static final _cell = RegExp(
    r'^([<>≤≥~≈]?\s*\d+(?:[.,]\d+)?)\s*(' + _units + r')?(?=\s|$)',
    caseSensitive: false,
  );
  static final _serving = RegExp(r'^\s*serving size\s*[:\-]?\s*(\d+(?:[.,]\d+)?\s*(?:g|ml))\s*$', caseSensitive: false);

  static bool observed(List<ObservedLabelLine> lines) =>
      lines.any((l) => _basis.hasMatch(l.text) ||
          RegExp(r'^\s*nutrition(?:al)?\b', caseSensitive: false).hasMatch(l.text)) ||
      lines.where((l) => _nutrient.hasMatch(l.text)).length >= 2;

  static double _y(ObservedLabelLine l) => (l.top! + l.bottom!) / 2;
  static int _height(ObservedLabelLine l) => l.bottom! - l.top!;

  static Map<String, dynamic>? parse(List<ObservedLabelLine> lines) {
    final located = lines.where((l) => !l.truncated && l.top != null && l.bottom != null &&
        l.left != null && l.right != null && _height(l) > 0 && l.right! > l.left!).toList()
      ..sort((a, b) => _y(a).compareTo(_y(b)));
    final grouped = <List<ObservedLabelLine>>[];
    for (final line in located) {
      if (grouped.isEmpty || (_y(line) - _y(grouped.last.first)).abs() >
          _height(grouped.last.first) * 0.48) {
        grouped.add([]);
      }
      grouped.last.add(line);
    }
    for (final group in grouped) {
      group.sort((a, b) => a.left!.compareTo(b.left!));
    }
    String join(List<ObservedLabelLine> group) =>
        group.map((l) => l.text.trim()).join(' ').trim();
    final start = grouped.indexWhere((group) => _basis.hasMatch(join(group)));
    if (start < 0) return null;
    final header = grouped[start];
    final rawHeader = join(header);
    final headers = <({String raw, String basis})>[];
    for (final match in _basis.allMatches(rawHeader)) {
      if (RegExp(r'(?:%|rda|dv|daily value|ri)\s*$', caseSensitive: false)
          .hasMatch(rawHeader.substring(0, match.start))) {
        continue;
      }
      final raw = match.group(0)!.trim();
      final folded = raw.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      final basis = folded.contains('100g') ? 'per100g' :
          folded.contains('100ml') ? 'per100mL' :
          folded.contains('serv') || folded.contains('portion') ? 'serving' : 'pack';
      if (headers.any((h) => h.basis == basis)) return null;
      headers.add((raw: raw, basis: basis));
    }
    if (headers.isEmpty || headers.length > 3) return null;

    // For separate header boxes, keep the value under its printed heading.
    // A spanning heading (e.g. "Every 100 g of ... contains") is not a column anchor.
    final anchors = header.where((l) => _basis.hasMatch(l.text.trim()) &&
        _basis.firstMatch(l.text.trim())!.group(0) == l.text.trim()).toList();
    final servings = located.where((l) => (_y(l) - _y(header.first)).abs() < _height(header.first) * 5)
        .map((l) => _serving.firstMatch(l.text)).whereType<RegExpMatch>().toList();
    final serving = servings.length == 1 && headers.any((h) => h.basis == 'serving') ? servings.single : null;
    final rows = <Map<String, dynamic>>[];
    final provenance = <String, Map<String, String>>{};
    final seen = <String>{};
    var previous = header.first;
    var rejected = false;
    for (final group in grouped.skip(start + 1)) {
      if (_y(group.first) - _y(previous) > _height(previous) * 5) break;
      final firstNutrient = group.indexWhere((l) => _nutrient.hasMatch(l.text));
      final row = firstNutrient < 0 ? group : group.sublist(firstNutrient);
      final raw = join(row);
      if (_basis.hasMatch(raw) ||
          RegExp(r'^(?:ingredients?|manufactur\w*|mfg|net\s+quantity|mrp|storage|directions|allergens?|may contain|contains)\b', caseSensitive: false).hasMatch(raw)) {
        break;
      }
      final m = _nutrient.firstMatch(raw);
      if (m == null) continue;
      previous = group.first;
      final name = m.group(1)!;
      final energy = RegExp(r'^(energy|calories)$', caseSensitive: false).hasMatch(name);
      var tail = raw.substring(m.end).trim();
      final unitMatch = _rowUnit.firstMatch(tail);
      final rowUnit = unitMatch?.group(1);
      if (unitMatch != null) tail = tail.substring(unitMatch.end).trim();
      final values = row.skip(1).where((l) => _cell.hasMatch(l.text.trim())).toList();
      if (anchors.length == headers.length && values.length == headers.length &&
          List.generate(values.length, (i) => i).any((i) =>
              values[i].right! < anchors[i].left! - _height(anchors[i]) ||
              values[i].left! > anchors[i].right! + _height(anchors[i]))) {
        rejected = true;
        continue;
      }
      final cells = <String, String>{};
      for (var i = 0; i < headers.length; i++) {
        final cell = _cell.firstMatch(tail);
        if (cell == null) break;
        final printed = cell.group(2);
        final unit = printed ?? rowUnit;
        if (unit == null || (rowUnit != null && unit.toLowerCase() != rowUnit.toLowerCase()) ||
            energy != const {'kcal', 'kj'}.contains(unit.toLowerCase())) {
          break;
        }
        final amount = double.tryParse(cell.group(1)!.replaceAll(RegExp(r'[^\d.,]'), '').replaceAll(',', '.'));
        if (amount == null || !amount.isFinite) break;
        if (headers[i].basis == 'per100g' && !energy) {
          final maximum = switch (unit.toLowerCase()) {
            'g' => 100, 'mg' => 100000, _ => 100000000,
          };
          if (amount > maximum) break;
        }
        cells['c${i + 1}'] = printed == null ? '${cell.group(1)} $unit' : cell.group(0)!.trim();
        tail = tail.substring(cell.end).trim();
      }
      // Never slide a lone value into the wrong column or reinterpret an RDA.
      if (cells.length != headers.length || (tail.isNotEmpty &&
          !RegExp(r'^\d+(?:[.,]\d+)?\s*%$').hasMatch(tail))) {
        rejected = true;
        continue;
      }
      if (!seen.add(name.toLowerCase())) return null;
      final id = 'n${rows.length + 1}';
      rows.add({'id': id, 'name': name, 'cells': cells});
      provenance[id] = {for (final key in cells.keys) key: 'observed_label'};
      if (rows.length == 20) break;
    }
    if (rows.isEmpty) return null;
    final headerText = rawHeader.toLowerCase();
    if (headerText.contains('as sold') && headerText.contains('as prepared')) return null;
    final state = headerText.contains('as prepared') ? 'as_prepared' :
        headerText.contains('as sold') ? 'as_sold' : 'unknown';
    return {
      if (rejected) 'unreadableNutritionRows': true,
      if (serving != null) 'servingDefinitions': [
        {'id': 's1', 'raw': serving.group(0), 'metricRaw': serving.group(1)},
      ],
      'nutritionTables': [
        {
          'id': 't1',
          'panelId': 'primary',
          'rawHeader': rawHeader,
          'state': state,
          'columns': [
            for (var i = 0; i < headers.length; i++)
              {'id': 'c${i + 1}', 'rawHeader': headers[i].raw,
                if (serving != null && headers[i].basis == 'serving') 'servingId': 's1',
                'basis': headers[i].basis, 'kind': 'amount'},
          ],
          'rows': rows,
        },
      ],
      'nutritionCellProvenance': provenance,
    };
  }
}
