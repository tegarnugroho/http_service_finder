import 'dart:convert';

import 'package:http_service_finder/http_service_finder.dart';

Future<void> main() async {
  final finder = ServiceFinder(
    signature: ServiceSignature(
      port: 8000,
      // GET only, and safe to send to a stranger: a sweep will hit every host
      // on the subnet with this exact request.
      path: '/health',
      isMatch: defaultNonHtmlOkMatcher,
    ),
    onLog: (message) => print('[discovery] $message'),
  );

  // Hints are tried right after loopback and before the /24 sweep. Extracting
  // them from config is your job - the package only takes plain hosts.
  final hint = _hostFromConfig('{"serviceHost": "http://127.0.0.1:8000/"}');

  final result = await finder.discover(
    priorityHosts: [if (hint != null) hint],
  );

  switch (result) {
    case DiscoveryFound(:final host, :final port, :final probed, :final elapsed):
      print('Found $host:$port after $probed probes in ${elapsed.inMilliseconds}ms');
    case DiscoveryNotFound(:final probed, :final elapsed):
      print('Nothing matched after $probed probes in ${elapsed.inMilliseconds}ms');
  }
}

/// Example of app-side config parsing. Returns null rather than throwing: a bad
/// hint should cost one candidate, not the whole search.
String? _hostFromConfig(String jsonString) {
  try {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map) return null;
    final raw = decoded['serviceHost'];
    if (raw is! String || raw.isEmpty) return null;
    final host = Uri.tryParse(raw)?.host;
    return (host == null || host.isEmpty) ? null : host;
  } catch (_) {
    return null;
  }
}
