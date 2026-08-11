import 'dart:io';

import 'service_signature.dart';

/// The two network primitives a sweep needs, behind one seam.
///
/// Everything above this interface is pure logic, so a search can be unit tested
/// without opening a socket - a hard requirement for CI.
abstract class NetworkProbe {
  /// Cheap liveness filter: can a TCP connection be opened at all?
  ///
  /// Sweeping a /24 with HTTP requests alone is dominated by dead hosts waiting
  /// out the full request timeout. A short connect attempt discards those in a
  /// fraction of the time, which is what keeps a 254-host sweep inside a few
  /// seconds.
  Future<bool> isPortOpen({
    required String host,
    required int port,
    required Duration timeout,
  });

  /// Identity check against a host that already accepted a connection.
  ///
  /// Returns true only when [signature]'s matcher accepts the response.
  Future<bool> probeHttp({
    required String host,
    required ServiceSignature signature,
    required Duration timeout,
  });

  /// IPv4 addresses of this machine's own interfaces, loopback excluded.
  Future<List<String>> localIpv4Addresses();
}

/// The only implementation that touches the network, built on `dart:io` alone so
/// the package stays dependency-free and runs unchanged on CLI, server and
/// Flutter.
class DartIoNetworkProbe implements NetworkProbe {
  const DartIoNetworkProbe();

  @override
  Future<bool> isPortOpen({
    required String host,
    required int port,
    required Duration timeout,
  }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return true;
    } catch (_) {
      // Refused, unreachable, timed out - all mean "not a candidate".
      return false;
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<bool> probeHttp({
    required String host,
    required ServiceSignature signature,
    required Duration timeout,
  }) async {
    // A short-lived client per probe, rather than one shared client:
    // `connectionTimeout` is a property of the client, not of a request, so a
    // shared client would force every probe to live with one fixed value. Only
    // hosts that already passed [isPortOpen] get here, so the number of clients
    // created is small.
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri.parse('http://$host:${signature.port}${signature.path}');
      final request = await client.getUrl(uri).timeout(timeout);

      // A redirect is not the service. Following one would let an unrelated
      // host hand the match to a third party.
      request.followRedirects = false;

      final response = await request.close().timeout(timeout);

      final headers = <String, List<String>>{};
      response.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values;
      });
      final statusCode = response.statusCode;

      // The body is never inspected, but it must be drained or the socket stays
      // open until the client is forced shut.
      await response.drain<void>().timeout(timeout);

      return signature.isMatch(statusCode, headers);
    } catch (_) {
      // Malformed response, timeout, connection reset - none of them is a match.
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<List<String>> localIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      return [
        for (final interface in interfaces)
          for (final address in interface.addresses) address.address,
      ];
    } catch (_) {
      // Platforms that refuse interface enumeration still get the loopback and
      // caller-supplied candidates.
      return const [];
    }
  }
}
