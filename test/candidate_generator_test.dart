import 'package:http_service_finder/http_service_finder.dart';
import 'package:test/test.dart';

void main() {
  group('CandidateGenerator.subnetHosts', () {
    test('expands a /24 and omits the address itself', () {
      final hosts = CandidateGenerator.subnetHosts('192.168.1.16');

      expect(hosts.length, 253, reason: '254 usable hosts minus self');
      expect(hosts.first, '192.168.1.1');
      expect(hosts.last, '192.168.1.254');
      expect(hosts, isNot(contains('192.168.1.16')));
      expect(hosts, isNot(contains('192.168.1.0')));
      expect(hosts, isNot(contains('192.168.1.255')));
    });

    test('yields nothing for anything that is not dotted-quad IPv4', () {
      for (final input in ['::1', '192.168.1', 'a.b.c.d', '', 'localhost']) {
        expect(
          CandidateGenerator.subnetHosts(input),
          isEmpty,
          reason: 'input: $input',
        );
      }
    });
  });

  group('CandidateGenerator.build', () {
    test('orders loopback, then priority hosts, then local addresses', () {
      final candidates = CandidateGenerator.build(
        localAddresses: ['192.168.1.16'],
        priorityHosts: ['10.0.0.5', '10.0.0.6'],
      );

      expect(candidates.priority, [
        '127.0.0.1',
        '10.0.0.5',
        '10.0.0.6',
        '192.168.1.16',
      ]);
      expect(candidates.sweep.first, '192.168.1.1');
    });

    test('dedupes a priority host that equals a local address', () {
      final candidates = CandidateGenerator.build(
        localAddresses: ['192.168.1.16'],
        priorityHosts: ['192.168.1.16'],
      );

      expect(candidates.priority, ['127.0.0.1', '192.168.1.16']);
      expect(
        candidates.priority.where((h) => h == '192.168.1.16').length,
        1,
        reason: 'the same host must never be probed twice',
      );
    });

    test('dedupes across the whole result, priority and sweep together', () {
      final candidates = CandidateGenerator.build(
        localAddresses: ['192.168.1.16', '192.168.1.16'],
        priorityHosts: ['192.168.1.77', '192.168.1.77'],
      );

      final all = [...candidates.priority, ...candidates.sweep];
      expect(all.toSet().length, all.length);
      expect(
        candidates.sweep,
        isNot(contains('192.168.1.77')),
        reason: 'already claimed as a priority candidate',
      );
    });

    test('skips blank hints without dropping the rest', () {
      final candidates = CandidateGenerator.build(
        localAddresses: const [],
        priorityHosts: ['', '10.0.0.5'],
      );

      expect(candidates.priority, ['127.0.0.1', '10.0.0.5']);
    });

    test('is loopback-only when the machine reports no interfaces', () {
      final candidates = CandidateGenerator.build(localAddresses: const []);

      expect(candidates.priority, ['127.0.0.1']);
      expect(candidates.sweep, isEmpty);
    });

    test('sweeps every subnet of a multi-homed machine', () {
      final candidates = CandidateGenerator.build(
        localAddresses: ['192.168.1.16', '10.0.0.9'],
      );

      expect(candidates.sweep, contains('192.168.1.200'));
      expect(candidates.sweep, contains('10.0.0.200'));
    });

    test('drops an unusable interface without losing the usable one', () {
      final candidates = CandidateGenerator.build(
        localAddresses: ['not-an-ip', '192.168.1.16'],
      );

      expect(candidates.sweep, contains('192.168.1.200'));
      expect(candidates.sweep.every((h) => h.startsWith('192.168.1.')), isTrue);
    });
  });
}
