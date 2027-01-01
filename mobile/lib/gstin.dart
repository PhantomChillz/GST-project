const _alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

final _standard = RegExp(
  r'^\d{2}(?:[A-Z]{5}\d{4}[A-Z]|[A-Z]{4}\d{5}[A-Z])[A-Z0-9]{3}$',
);
final _nonResident = RegExp(r'^\d{4}[A-Z]{3}\d{5}NR[A-Z0-9]$');
final _token = RegExp(r'(?:^|[^A-Z0-9])([A-Z0-9]{15})(?![A-Z0-9])');
final _label = RegExp(
  r'\b(?:GST[\s./-]*(?:IN\b|NO\b\.?|NUMBER\b)|GST\b)\s*[:#.\-–—]*\s*',
);
final _separated = RegExp(r'^(?:[A-Z0-9][ \t.-]*){14}[A-Z0-9](?![A-Z0-9])');
final _whitespace = RegExp(r'\s');
final _nonAlphanumeric = RegExp(r'[^A-Z0-9]');

String normalizeGstin(String value) =>
    value.toUpperCase().replaceAll(_whitespace, '');

// Preserve incomplete or invalid printed identifiers for an explicit review.
// They must never be passed to the registry as valid GSTINs.
List<String> findUnverifiedGstins(String text) {
  final lines = text
      .toUpperCase()
      .split(RegExp(r'[\n\f]'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final result = <String>{};
  final token = RegExp(r'^[0-9]{2}[A-Z0-9]{8,15}(?:[)\]])?(?![A-Z0-9])');
  for (var i = 0; i < lines.length; i++) {
    for (final label in _label.allMatches(lines[i])) {
      final suffix = lines[i].substring(label.end).trim();
      final following = suffix.isEmpty && i + 1 < lines.length
          ? lines[i + 1]
          : suffix;
      final candidate = token.stringMatch(following);
      if (candidate != null && !isGstin(candidate)) result.add(candidate);
    }
  }
  return result.toList();
}

String? gstinValidationMessage(String value) {
  final gstin = normalizeGstin(value);
  if (gstin.length != 15) {
    return '${gstin.length} of 15 characters. Compare with the GSTIN on the bill.';
  }
  if (!_standard.hasMatch(gstin) && !_nonResident.hasMatch(gstin)) {
    return '15 characters read. Some letters or digits are in the wrong positions.';
  }
  if (!isGstin(gstin)) {
    return '15 characters read, but the checksum fails. Check similar-looking letters and numbers.';
  }
  return null;
}

/// Suggest single-character OCR confusions, never automatically query them.
List<String> suggestGstins(String value) {
  final gstin = normalizeGstin(value);
  if (gstin.length != 15 || isGstin(gstin)) return [];
  const confusions = {
    '0': 'OQ',
    'O': '0',
    'Q': '0',
    '1': 'IL',
    'I': '1',
    'L': '1',
    '2': 'Z',
    'Z': '2',
    '5': 'S',
    'S': '5',
    '8': 'B',
    'B': '8',
    '6': 'G',
    'G': '6',
  };
  final result = <String>[];
  for (var i = 0; i < gstin.length; i++) {
    for (final replacement in (confusions[gstin[i]] ?? '').split('')) {
      final candidate = gstin.replaceRange(i, i + 1, replacement);
      if (isGstin(candidate)) result.add(candidate);
    }
  }
  return result;
}

bool isGstin(String value) {
  if (!_standard.hasMatch(value) && !_nonResident.hasMatch(value)) return false;

  var sum = 0;
  for (var index = 0; index < 14; index++) {
    final product = _alphabet.indexOf(value[index]) * (index.isOdd ? 2 : 1);
    sum += product ~/ 36 + product % 36;
  }
  return value[14] == _alphabet[(36 - sum % 36) % 36];
}

List<String> findGstins(String text) {
  final lines = text
      .toUpperCase()
      .split(RegExp(r'[\n\f]'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final matches = <String>{};
  final labeled = <String>{};

  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    for (final match in _token.allMatches(line)) {
      final candidate = match[1]!;
      if (isGstin(candidate)) matches.add(candidate);
    }
    for (final label in _label.allMatches(line)) {
      final suffix = line.substring(label.end).trimLeft();
      final following = suffix.isEmpty && index + 1 < lines.length
          ? lines[index + 1]
          : suffix;
      final candidate = _separated
          .stringMatch(following)
          ?.replaceAll(_nonAlphanumeric, '');
      if (candidate != null && isGstin(candidate)) labeled.add(candidate);
    }
  }

  return {...labeled, ...matches}.toList();
}
