import 'package:http_service_finder/http_service_finder.dart';
import 'package:test/test.dart';

/// In-memory network. No socket is ever opened, so these tests are CI-safe.
class _FakeProbe implements NetworkProbe {
  _FakeProbe({
    this.openPorts = const {},
    this.matchingHosts = const {},
    this.localAddresses = const ['192.168.1.16'],
    this.delay = Duration.zero,
  });

  /// Hosts that accept a TCP connection - including impostors that are NOT the
  /// service being looked for.
  final Set<String> openPorts;

  /// Hosts whose HTTP response the signature would accept.
  final Set<String> matchingHosts;
  final List<String> localAddresses;

  /// Injected per-probe latency, used to drive the budget past its deadline.
  final Duration delay;

  final List<String> tcpProbed = [];
  final List<String> httpProbed = [];

  @override
  Future<bool> isPortOpen({
    required String host,
    required int port,
    required Duration timeout,
  }) async {
    tcpProbed.add(host);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return openPorts.contains(host) || matchingHosts.contains(host);
  }

  @override
  Future<bool> probeHttp({
    required String host,
    required ServiceSignature signature,
    required Duration timeout,
  }) async {
    httpProbed.add(host);
    return matchingHosts.contains(host);
  }

  @override
  Future<List<String>> localIpv4Addresses() async => localAddresses;
}

ServiceSignature get _signature => ServiceSignature(
  port: 8000,
  path: '/health',
  isMatch: defaultNonHtmlOkMatcher,
);

void main() {
  group('defaultNonHtmlOkMatcher', () {
    test('accepts a 2xx that is not an HTML page', () {
      expect(
        defaultNonHtmlOkMatcher(200, {
          'content-type': ['application/json'],
        }),
        isTrue,
      );
      expect(defaultNonHtmlOkMatcher(204, const {}), isTrue);
    });

    test('rejects a 2xx HTML page', () {
      // A catch-all web server answering every path with a landing page must
      // not be mistaken for the service.
      expect(
        defaultNonHtmlOkMatcher(200, {
          'content-type': ['text/html; charset=utf-8'],
        }),
        isFalse,
      );
    });

    test('rejects non-2xx and unknown status', () {
      for (final code in [null, 301, 400, 404, 500]) {
        expect(
          defaultNonHtmlOkMatcher(code, {
            'content-type': ['application/json'],
          }),
          isFalse,
          reason: 'status: $code',
        );
      }
    });
  });

  group('ServiceFinder.discover', () {
    test('a hit on loopback costs exactly one probe', () async {
      final probe = _FakeProbe(matchingHosts: {'127.0.0.1'});

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
      ).discover();

      expect(result, isA<DiscoveryFound>());
      expect((result as DiscoveryFound).host, '127.0.0.1');
      expect(result.port, 8000);
      expect(result.probed, 1);
      expect(probe.tcpProbed, ['127.0.0.1']);
    });

    test('tries priority hosts before the machine own addresses', () async {
      final probe = _FakeProbe(matchingHosts: {'10.0.0.5'});

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
      ).discover(priorityHosts: ['10.0.0.5']);

      expect((result as DiscoveryFound).host, '10.0.0.5');
      expect(probe.tcpProbed, ['127.0.0.1', '10.0.0.5']);
    });

    test('a hit mid-sweep stops the remaining batches', () async {
      // .30 sits in the second batch of 24.
      final probe = _FakeProbe(matchingHosts: {'192.168.1.30'});

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
        concurrency: 24,
      ).discover();

      expect((result as DiscoveryFound).host, '192.168.1.30');
      expect(
        probe.tcpProbed,
        isNot(contains('192.168.1.254')),
        reason: 'later batches must never run once a batch matched',
      );
      expect(probe.tcpProbed.length, lessThan(100));
    });

    test('an open port alone is not a match', () async {
      // Something else is listening on the port across the whole subnet.
      final probe = _FakeProbe(
        openPorts: {
          '127.0.0.1',
          for (var i = 1; i <= 254; i++) '192.168.1.$i',
        },
      );

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
      ).discover();

      expect(result, isA<DiscoveryNotFound>());
      expect(
        probe.httpProbed,
        isNotEmpty,
        reason: 'open ports must be escalated to the identity check',
      );
    });

    test('skips the HTTP probe for hosts with a closed port', () async {
      final probe = _FakeProbe(openPorts: {'192.168.1.77'});

      await ServiceFinder(signature: _signature, probe: probe).discover();

      expect(
        probe.httpProbed,
        ['192.168.1.77'],
        reason: 'dead hosts must be filtered by the cheap TCP check',
      );
    });

    test('exhausts every candidate then reports the probed count', () async {
      final probe = _FakeProbe();

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
      ).discover();

      expect(result, isA<DiscoveryNotFound>());
      // loopback + own address, then the /24 minus self.
      expect(result.probed, 2 + 253);
      expect(probe.tcpProbed.length, result.probed);
    });

    test('stops early once the total budget is spent', () async {
      // 5ms per probe against a 40ms budget: the sweep cannot finish.
      final probe = _FakeProbe(delay: const Duration(milliseconds: 5));

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
        concurrency: 4,
        totalBudget: const Duration(milliseconds: 40),
      ).discover();

      expect(result, isA<DiscoveryNotFound>());
      expect(
        result.probed,
        lessThan(255),
        reason: 'the deadline must cut the sweep short',
      );
    });

    test('survives a machine with no network interfaces', () async {
      final probe = _FakeProbe(localAddresses: const []);

      final result = await ServiceFinder(
        signature: _signature,
        probe: probe,
      ).discover();

      expect(result, isA<DiscoveryNotFound>());
      expect(probe.tcpProbed, ['127.0.0.1']);
    });

    test('emits one summary log line per run, not one per candidate', () async {
      final logs = <String>[];
      final probe = _FakeProbe(matchingHosts: {'127.0.0.1'});

      await ServiceFinder(
        signature: _signature,
        probe: probe,
        onLog: logs.add,
      ).discover();

      expect(logs, hasLength(1));
      expect(logs.single, contains('127.0.0.1:8000'));
    });
  });
}
