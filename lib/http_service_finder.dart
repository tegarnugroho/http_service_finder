/// Sweeps the local network for an HTTP service and confirms its identity with
/// a matcher you define, instead of trusting an open port.
///
/// ```dart
/// final finder = ServiceFinder(
///   signature: const ServiceSignature(
///     port: 8000,
///     path: '/health',
///     isMatch: defaultNonHtmlOkMatcher,
///   ),
/// );
///
/// switch (await finder.discover()) {
///   case DiscoveryFound(:final host, :final port):
///     print('found at $host:$port');
///   case DiscoveryNotFound():
///     print('nothing answered');
/// }
/// ```
library;

export 'src/candidate_generator.dart' show CandidateGenerator;
export 'src/discovery_result.dart';
export 'src/network_probe.dart';
export 'src/service_finder.dart';
export 'src/service_signature.dart';
