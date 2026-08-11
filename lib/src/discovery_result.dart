/// Outcome of one [ServiceFinder.discover] run.
///
/// Sealed, so a `switch` over it is checked at compile time and cannot silently
/// miss a case when the package grows.
sealed class DiscoveryResult {
  const DiscoveryResult({required this.probed, required this.elapsed});

  /// How many candidates were actually reached before the run ended. Lower than
  /// the candidate count whenever the search short-circuits on a hit or runs
  /// out of budget.
  final int probed;

  /// Wall-clock time of the run.
  final Duration elapsed;
}

/// A host answered on the signature's port and path, and the matcher accepted
/// the response.
final class DiscoveryFound extends DiscoveryResult {
  const DiscoveryFound({
    required this.host,
    required this.port,
    required super.probed,
    required super.elapsed,
  });

  final String host;
  final int port;

  @override
  String toString() =>
      'DiscoveryFound($host:$port, probed: $probed, elapsed: $elapsed)';
}

/// Every candidate was tried (or the budget ran out) without a match.
///
/// Not an error: "nothing is listening here" is a normal answer, and the caller
/// usually has a fallback such as manual entry.
final class DiscoveryNotFound extends DiscoveryResult {
  const DiscoveryNotFound({required super.probed, required super.elapsed});

  @override
  String toString() =>
      'DiscoveryNotFound(probed: $probed, elapsed: $elapsed)';
}
