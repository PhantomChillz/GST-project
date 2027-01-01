import 'dart:convert';
import 'dart:io';

import '../../mobile/lib/gstin.dart';
import 'score.dart' show editDistance;

void main(List<String> args) {
  final directory = args[0];
  final manifest = (jsonDecode(
    File('$directory/manifest.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();
  final expected = {for (final row in manifest) row['id']: row};
  final seen = <String>{};
  final groups = <String, List<int>>{};
  final times = <double>[];
  for (final line in File(args[1]).readAsLinesSync()) {
    final result = jsonDecode(line) as Map<String, dynamic>;
    final id = result['id'] as String;
    if (!seen.add(id)) throw StateError('Duplicate $id');
    final sample = expected[id]!;
    final seller = sample['expected'] as String?;
    final buyer = sample['buyer'] as String?;
    final candidates = findGstins(result['text'] as String);
    final verified = seller != null && isGstin(seller);
    var closest = seller?.length ?? 0;
    if (verified) {
      for (final token in RegExp(
        r'[A-Z0-9]{10,18}',
      ).allMatches((result['text'] as String).toUpperCase())) {
        final distance = editDistance(seller, token.group(0)!);
        if (distance < closest) closest = distance;
      }
    }
    for (final group in {
      'all',
      'layout:${sample['layout']}',
      'level:${sample['level']}',
      'split:${sample['split'] ?? 'real'}',
    }) {
      final c = groups.putIfAbsent(group, () => List.filled(11, 0));
      c[0]++;
      if (candidates.isNotEmpty) c[1]++;
      if (verified) {
        c[2]++;
        c[9] += closest;
        c[10] += seller.length;
        if (candidates.contains(seller)) c[3]++;
        if (candidates.length == 1 && candidates.single == seller) c[4]++;
        if (candidates.length == 1 && candidates.single != seller) c[5]++;
        c[6] += candidates.where((v) => v != seller && v != buyer).length;
      } else if (sample['label_status'] == 'unlabeled') {
        c[7]++;
      } else {
        c[8]++;
      }
    }
    times.add((result['milliseconds'] as num).toDouble());
  }
  if (seen.length != expected.length)
    throw StateError('Missing ${expected.length - seen.length} rows');
  times.sort();
  final data = {
    'groups': {
      for (final item in groups.entries)
        item.key: {
          'images': item.value[0],
          'any_valid_gstin': item.value[1],
          'valid_seller_labels': item.value[2],
          'seller_detected': item.value[3],
          'seller_only': item.value[4],
          'wrong_automatic_candidate': item.value[5],
          'unlabelled_candidates': item.value[6],
          'unlabeled_real': item.value[7],
          'no_valid_seller_label': item.value[8],
          'nearest_raw_token_character_accuracy': item.value[10] == 0
              ? null
              : 1 - item.value[9] / item.value[10],
        },
    },
    'median_ms': times[times.length ~/ 2].round(),
  };
  final path = args[1].replaceFirst(RegExp(r'\.jsonl$'), '-score.json');
  File(path)
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
  print(jsonEncode(data['groups'] as Object));
}
