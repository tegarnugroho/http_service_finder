import 'dart:async';

import 'candidate_generator.dart';
import 'discovery_result.dart';
import 'network_probe.dart';
import 'service_signature.dart';

/// Finds a service on the local network by probing candidate hosts and letting
/// [ServiceSignature.isMatch] decide which answer is the real one.
class ServiceFinder {
  ServiceFinder({
    required this.signature,
    NetworkProbe? probe,
    this.concurrency = 24,
    this.tcpTimeout = const Duration(milliseconds: 400),
    this.httpTimeout = const Duration(milliseconds: 1500),
    this.totalBudget = const Duration(seconds: 15),
    this.onLog,
  }) : probe = probe ?? const DartIoNetworkProbe();

  final ServiceSignature signature;
  final NetworkProbe probe;

  /// Budget maths for the worst case - a full /24 with nothing listening:
  ///
  ///   254 hosts / 24 in flight = ~11 batches x 400ms connect timeout = ~4.3s
  ///
  /// Dead hosts never reach the HTTP phase, so the sweep is bounded by the TCP
  /// timeout. Hosts that DO accept a connection add one [httpTimeout] each,
  /// still well inside the budget unless most of the subnet listens on the same
  /// port. [totalBudget] is the hard stop that covers that pathological case.
  final int concurrency;
  final Duration tcpTimeout;
  final Duration httpTimeout;
  final Duration totalBudget;

  /// One summary line per run, never per candidate - a /24 sweep would otherwise
  /// push 254 entries into whatever the host app logs to.
  final void Function(String message)? onLog;

  /// Probes, in order: `127.0.0.1`, then [priorityHosts], then this machine's
  /// own interface addresses, then a /24 sweep around each of those.
  ///
  /// Returns as soon as a host matches.
  Future<DiscoveryResult> discover({
    List<String> priorityHosts = const [],
  }) async {
    final stopwatch = Stopwatch()..start();
    final deadline = DateTime.now().add(totalBudget);

    final localAddresses = await probe.localIpv4Addresses();
    final candidates = CandidateGenerator.build(
      localAddresses: localAddresses,
      priorityHosts: priorityHosts,
    );

    var probed = 0;

    // Priority candidates run one at a time so a hit on loopback costs a single
    // probe instead of a full first batch.
    for (final host in candidates.priority) {
      if (DateTime.now().isAfter(deadline)) break;
      probed++;
      if (await _isMatch(host)) {
        return _found(host, stopwatch, probed);
      }
    }

    // Batched rather than a single 254-wide fan-out, so an early hit stops the
    // remaining work instead of leaving hundreds of sockets in flight.
    final sweep = candidates.sweep;
    for (var start = 0; start < sweep.length; start += concurrency) {
      if (DateTime.now().isAfter(deadline)) break;

      final batch = sweep.skip(start).take(concurrency).toList();
      probed += batch.length;

      final results = await Future.wait(batch.map(_isMatch));
      final index = results.indexOf(true);
      if (index != -1) {
        return _found(batch[index], stopwatch, probed);
      }
    }

    stopwatch.stop();
    final total = candidates.priority.length + sweep.length;
    onLog?.call(
      'Service not found on port ${signature.port} '
      '($total candidates, $probed probed, ${stopwatch.elapsedMilliseconds}ms)',
    );
    return DiscoveryNotFound(probed: probed, elapsed: stopwatch.elapsed);
  }

  DiscoveryFound _found(String host, Stopwatch stopwatch, int probed) {
    stopwatch.stop();
    onLog?.call(
      'Service found at $host:${signature.port} '
      '($probed probed, ${stopwatch.elapsedMilliseconds}ms)',
    );
    return DiscoveryFound(
      host: host,
      port: signature.port,
      probed: probed,
      elapsed: stopwatch.elapsed,
    );
  }

  /// TCP first: a dead host is rejected in [tcpTimeout] instead of waiting out
  /// [httpTimeout]. An open port alone is never a match - the signature still
  /// has to accept the response.
  Future<bool> _isMatch(String host) async {
    final isOpen = await probe.isPortOpen(
      host: host,
      port: signature.port,
      timeout: tcpTimeout,
    );
    if (!isOpen) return false;

    return probe.probeHttp(
      host: host,
      signature: signature,
      timeout: httpTimeout,
    );
  }
}
