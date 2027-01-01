import 'dart:convert';
import 'dart:io';

import '../../mobile/lib/gstin.dart';

int editDistance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final next = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      final costs = [
        previous[j] + 1,
        next[j - 1] + 1,
        previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      ];
      next.add(costs.reduce((a, b) => a < b ? a : b));
    }
    previous = next;
  }
  return previous.last;
}

void main(List<String> args) {
  final manifest = (jsonDecode(
    File('${args.first}/manifest.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();
  final expected = {for (final row in manifest) row['id'] as String: row};
  final totals = <String, List<int>>{};
  final times = <double>[];
  final seen = <String>{};
  var characterErrors = 0;
  var characterCount = 0;
  for (final line in File(args[1]).readAsLinesSync()) {
    final result = jsonDecode(line) as Map<String, dynamic>;
    final id = result['id'] as String;
    if (!seen.add(id)) throw StateError('Duplicate result: $id');
    final sample = expected[id]!;
    final seller = sample['expected'] as String;
    final buyer = sample['buyer'] as String?;
    final candidates = findGstins(result['text'] as String);
    final rawTokens = RegExp(r'[A-Z0-9]{10,18}')
        .allMatches((result['text'] as String).toUpperCase());
    var closest = seller.length;
    for (final token in rawTokens) {
      final distance = editDistance(seller, token.group(0)!);
      if (distance < closest) closest = distance;
    }
    characterErrors += closest;
    characterCount += seller.length;
    final singleWrong = candidates.length == 1 && candidates.single != seller;
    final wrong = candidates
        .where((candidate) => candidate != seller && candidate != buyer)
        .length;
    for (final group in [
      'all',
      sample['layout'] as String,
      sample['level'] as String,
    ]) {
      final count = totals.putIfAbsent(group, () => [0, 0, 0, 0, 0]);
      count[0]++;
      if (candidates.contains(seller)) count[1]++;
      if (candidates.length == 1 && candidates.single == seller) count[2]++;
      if (singleWrong) count[3]++;
      count[4] += wrong;
    }
    times.add((result['milliseconds'] as num).toDouble());
  }
  if (seen.length != expected.length)
    throw StateError('Missing results: ${expected.length - seen.length}');
  times.sort();
  print(
    jsonEncode({
      'groups': {
        for (final entry in totals.entries)
          entry.key: {
            'samples': entry.value[0],
            'seller_detected': entry.value[1],
            'seller_only': entry.value[2],
            'wrong_automatic_candidate': entry.value[3],
            'unlabelled_candidates': entry.value[4],
          },
      },
      'median_ms': times[times.length ~/ 2].round(),
      'nearest_raw_token_character_accuracy':
          1 - characterErrors / characterCount,
    }),
  );
}
