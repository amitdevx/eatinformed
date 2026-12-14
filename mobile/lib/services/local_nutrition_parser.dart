import 'label_vision.dart';

/// Conservative geometry parser. It retains printed values and refuses to assign a basis
/// when the OCR did not observe one. ParsedLabelDetails performs unit interpretation.
class LocalNutritionParser {
  const LocalNutritionParser._();

  static final _basis = RegExp(
    r'per\s*(?:100\s*(?:g|ml)|serv(?:ing|e)|portion|pack)',
    caseSensitive: false,
  );
  static final _nutrient = RegExp(
    r'^\s*(energy|calories|total\s+fat|fat|saturat(?:ed|es)|carbohydrate[s]?|carbs|sugars?|fibre|fiber|protein|salt|sodium)\b\s*[:\-]?\s*',
    caseSensitive: false,
  );
  static final _quantity = RegExp(
    // A printed daily-value percentage is not an amount for a per-100 g or
    // serving column. Keep only measurements with an observed physical unit.
    r'(?<![A-Za-z0-9])(?:[<>≤≥~≈]\s*)?\d+(?:[.,]\d+)?\s*(?:kcal|kj|mg|µg|μg|mcg|g)(?![A-Za-z])',
    caseSensitive: false,
  );

  static Map<String, dynamic>? parse(List<ObservedLabelLine> lines) {
    final located = lines.where((l) => l.top != null && l.bottom != null && l.left != null && l.right != null).toList()
      ..sort((a, b) {
        final y = a.top!.compareTo(b.top!);
        return y != 0 ? y : a.left!.compareTo(b.left!);
      });
    if (located.isEmpty) return null;
    final header = located.where((line) => _basis.hasMatch(line.text)).firstOrNull;
    if (header == null) return null;
    final headerY = (header.top! + header.bottom!) / 2;
    final headerLines = located.where((line) {
      final center = (line.top! + line.bottom!) / 2;
      return (center - headerY).abs() <= 12;
    }).toList()..sort((a, b) => a.left!.compareTo(b.left!));
    final rawHeader = headerLines.map((line) => line.text.trim()).join(' ');
    final headers = <({String raw, String basis})>[];
    for (final match in _basis.allMatches(rawHeader)) {
      final raw = match.group(0)!.trim();
      final folded = raw.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      final basis = folded.contains('100g') ? 'per100g' :
          folded.contains('100ml') ? 'per100mL' :
          folded.contains('serv') || folded.contains('portion') ? 'serving' : 'pack';
      headers.add((raw: raw, basis: basis));
    }
    if (headers.isEmpty || headers.length > 3) return null;

    final grouped = <List<ObservedLabelLine>>[];
    for (final line in located) {
      final center = (line.top! + line.bottom!) / 2;
      if (center <= headerY + 5 || center > headerY + 600) continue;
      if (grouped.isEmpty) {
        grouped.add([line]);
        continue;
      }
      final prior = grouped.last.first;
      final priorCenter = (prior.top! + prior.bottom!) / 2;
      final tolerance = ((prior.bottom! - prior.top!) / 2).clamp(7.0, 18.0);
      if ((center - priorCenter).abs() <= tolerance) {
        grouped.last.add(line);
      } else {
        grouped.add([line]);
      }
    }

    final rows = <Map<String, dynamic>>[];
    final provenance = <String, Map<String, String>>{};
    for (final group in grouped) {
      group.sort((a, b) => a.left!.compareTo(b.left!));
      final raw = group.map((line) => line.text.trim()).where((value) => value.isNotEmpty).join(' ');
      final nutrient = _nutrient.firstMatch(raw);
      if (nutrient == null) continue;
      final name = nutrient.group(1)!.trim();
      final tail = raw.substring(nutrient.end);
      final values = _quantity.allMatches(tail).map((match) => match.group(0)!.trim()).toList();
      if (values.length != headers.length || values.isEmpty) continue;
      final id = 'n${rows.length + 1}';
      final cells = <String, String>{};
      for (var i = 0; i < headers.length; i++) {
        cells['c${i + 1}'] = values[i];
      }
      rows.add({'id': id, 'name': name, 'cells': cells});
      provenance[id] = {for (final key in cells.keys) key: 'observed_label'};
      if (rows.length == 20) break;
    }
    if (rows.isEmpty) return null;
    final headerText = rawHeader.toLowerCase();
    final state = headerText.contains('as prepared') ? 'as_prepared' :
        headerText.contains('as sold') ? 'as_sold' : 'unknown';
    return {
      'nutritionTables': [
        {
          'id': 't1',
          'panelId': 'primary',
          'rawHeader': rawHeader,
          'state': state,
          'columns': [
            for (var i = 0; i < headers.length; i++)
              {'id': 'c${i + 1}', 'rawHeader': headers[i].raw,
                'basis': headers[i].basis, 'kind': 'amount'},
          ],
          'rows': rows,
        },
      ],
      'nutritionCellProvenance': provenance,
    };
  }
}
