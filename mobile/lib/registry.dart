import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const _configured = String.fromEnvironment('GST_API_BASE');
const _pilotToken = String.fromEnvironment('GST_PILOT_TOKEN');

Uri? get _apiBase {
  if (_configured.isEmpty) return kIsWeb ? Uri.base : null;
  final uri = Uri.tryParse(_configured);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme == 'https') return uri;
  if (kDebugMode &&
      uri.scheme == 'http' &&
      const ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host)) {
    return uri;
  }
  return null;
}

enum RegistryOutcome { active, inactive, notFound, reported, unavailable }

class RegistryResult {
  final RegistryOutcome outcome;
  final Map<String, dynamic> data;
  final String? message;
  final bool retryable;

  const RegistryResult(
    this.outcome,
    this.data, {
    this.message,
    this.retryable = false,
  });

  String? get status => data['status'] as String?;
  Map<String, dynamic> get taxpayer =>
      (data['taxpayer'] as Map<String, dynamic>?) ?? const {};
}

Future<RegistryResult> verifyGstin(String gstin) async {
  final endpoint = _apiBase?.resolve('/api/verify');
  if (endpoint == null) {
    return const RegistryResult(
      RegistryOutcome.unavailable,
      {},
      message: 'Live GST search is not connected in this build.',
    );
  }

  try {
    final response = await http
        .post(
          endpoint,
          headers: {
            'content-type': 'application/json',
            if (_pilotToken.isNotEmpty) 'authorization': 'Bearer $_pilotToken',
          },
          body: jsonEncode({'gstin': gstin}),
        )
        .timeout(const Duration(seconds: 34));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (data['gstin'] == gstin) {
      if (response.statusCode == 200) {
        final outcome = switch (data['outcome']) {
          'active' => RegistryOutcome.active,
          'inactive' => RegistryOutcome.inactive,
          'not_found' => RegistryOutcome.notFound,
          'other_status' => RegistryOutcome.reported,
          _ => RegistryOutcome.unavailable,
        };
        return RegistryResult(outcome, {
          'gstin': gstin,
          'status': data['status'],
          'source': data['source'],
          'checkedAt': data['checkedAt'],
          'taxpayer': data['taxpayer'],
        });
      }
      if (data['message'] case final String message
          when data['outcome'] == 'unavailable') {
        return RegistryResult(
          RegistryOutcome.unavailable,
          {},
          message: message,
          retryable: data['retryable'] == true,
        );
      }
    }
  } catch (_) {
    // Report failed or malformed responses without assigning a registry status.
  }
  return const RegistryResult(
    RegistryOutcome.unavailable,
    {},
    message: 'The GST lookup could not be reached.',
    retryable: true,
  );
}
