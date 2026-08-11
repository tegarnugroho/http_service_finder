/// Builds the ordered, deduped list of hosts a sweep will try.
///
/// Pure: takes the machine's own addresses and the caller's hints as plain
/// strings, so ordering and dedupe can be tested without a network.
abstract final class CandidateGenerator {
  /// Loopback first - when the service runs on the same machine, the whole
  /// sweep collapses into one probe.
  static const String loopback = '127.0.0.1';

  /// A /24 has 254 usable host addresses (.1 to .254); .0 and .255 are the
  /// network and broadcast addresses and are never probed.
  ///
  /// Only /24 is swept. Dart exposes no netmask through `NetworkInterface`, so
  /// a wider prefix cannot be detected at runtime - pass those hosts through
  /// `priorityHosts` instead.
  static const int subnetFirstHost = 1;
  static const int subnetLastHost = 254;

  /// The candidates, already split at the boundary the search cares about.
  ///
  /// Returning the split rather than one list plus a count is deliberate: the
  /// count would have to be derived arithmetically (loopback + hints + locals),
  /// which silently disagrees with the list whenever dedupe drops an entry - a
  /// hint that equals a local address, or a blank one.
  ///
  /// Priority order:
  ///   1. loopback
  ///   2. [priorityHosts], in the order given
  ///   3. this machine's own interface addresses
  ///
  /// Those resolve in milliseconds; the /24 sweep around each local address only
  /// pays for itself when they all miss.
  static ({List<String> priority, List<String> sweep}) build({
    required List<String> localAddresses,
    List<String> priorityHosts = const [],
  }) {
    final seen = <String>{};
    final priority = <String>[];
    final sweep = <String>[];

    void add(List<String> into, String? host) {
      if (host == null || host.isEmpty) return;
      if (seen.add(host)) into.add(host);
    }

    add(priority, loopback);
    for (final host in priorityHosts) {
      add(priority, host);
    }
    for (final address in localAddresses) {
      add(priority, address);
    }

    for (final address in localAddresses) {
      for (final host in subnetHosts(address)) {
        add(sweep, host);
      }
    }

    return (priority: priority, sweep: sweep);
  }

  /// x.y.z.1 - x.y.z.254 for the /24 containing [address], with [address] itself
  /// omitted (it is already a higher-priority candidate).
  ///
  /// Anything that is not dotted-quad IPv4 yields an empty list instead of
  /// throwing: one unusable interface must not abort a search.
  static List<String> subnetHosts(String address) {
    final octets = address.split('.');
    if (octets.length != 4) return const [];
    if (octets.any((o) => int.tryParse(o) == null)) return const [];

    final prefix = octets.take(3).join('.');
    final self = octets.last;

    return [
      for (var host = subnetFirstHost; host <= subnetLastHost; host++)
        if (host.toString() != self) '$prefix.$host',
    ];
  }
}
