# http_service_finder

Finds an HTTP service on the local network when you know what it *is* but not
where it *is* — a POS looking for its till server, a kiosk looking for a print
controller, a dev tool looking for a companion daemon.

An open port proves nothing. This package confirms identity with a matcher you
define, and only reports a host that passes it.

Zero runtime dependencies. Pure `dart:io`, so it runs unchanged on CLI, server
and Flutter.

## Install

```yaml
dependencies:
  http_service_finder: ^0.1.1
```

## Usage

```dart
import 'package:http_service_finder/http_service_finder.dart';

final finder = ServiceFinder(
  signature: ServiceSignature(
    port: 8000,
    path: '/health',
    isMatch: defaultNonHtmlOkMatcher,
  ),
);

switch (await finder.discover(priorityHosts: ['127.0.0.1'])) {
  case DiscoveryFound(:final host, :final port):
    print('found at $host:$port');
  case DiscoveryNotFound(:final probed):
    print('nothing matched after $probed probes');
}
```

## Search order

```
1. 127.0.0.1                  the service may run on this machine
2. priorityHosts              your hints, in the order given
3. own interface IPs          e.g. 192.168.1.16
   ── the three above run one at a time; a hit here costs a single probe ──
4. /24 around each local IP   192.168.1.1 … .254, batched, concurrency 24
```

Each candidate goes through two phases:

1. **TCP connect** (400 ms). Dead hosts are discarded here — this is what keeps
   a 254-host sweep inside a few seconds instead of minutes.
2. **HTTP GET** (1.5 s), only for hosts that accepted a connection. The matcher
   decides.

The search returns as soon as one host matches.

Cost when nothing is listening, at the default concurrency 24 and 400 ms TCP
timeout — roughly `hosts / 24 × 400 ms`:

| Local interfaces | Candidates | Measured |
|---|---|---|
| 1 | ~257 | ~4–5 s |
| 2 | 510 | 10.6 s |

`totalBudget` (default 15 s) is a hard stop, not a target: once it passes, the
search returns `DiscoveryNotFound` with whatever it managed to probe. On a
machine with three or more active interfaces, raise it or narrow the search with
`priorityHosts`.

## Define your own matcher

`defaultNonHtmlOkMatcher` accepts any 2xx that is not `text/html`. The HTML
exclusion matters — a catch-all web server or captive portal answers every path
with a 200 landing page, so status alone would accept it.

Treat that as a floor, not a good matcher. If your service returns anything only
it would return, match on that:

```dart
ServiceSignature(
  port: 8000,
  path: '/identity',
  isMatch: (status, headers) =>
      status == 200 && headers['x-service-name']?.contains('my-service') == true,
);
```

The matcher receives the status code and lower-cased headers. It does not
receive the body: the body is drained and discarded so a large or hostile
response from an unknown host cannot be buffered. Header- and status-based
identity is enough for a discovery step — verify anything deeper after
connecting.

## The probe path must be side-effect free

A sweep sends your `path` to **every host on the subnet**. Use a GET that only
reports health or identity.

Never point it at a pairing, registration, login, or transaction-allocating
endpoint. The first stranger that answers would receive it — and on a device
that pairs on contact, that means pairing with the wrong machine.

## Limitations

- **/24 only.** Dart exposes no netmask through `NetworkInterface`, so a wider
  prefix cannot be detected at runtime. On a /23 or /22, pass the extra hosts
  through `priorityHosts`.
- **IPv4 only.** IPv6 addresses are ignored when enumerating interfaces.
- **HTTP, not HTTPS.** Probes are plain `http://`.
- Redirects are not followed — a redirect is not the service.

## Testing

`NetworkProbe` is the single seam that touches the network. Implement it to test
a search without opening a socket:

```dart
class FakeProbe implements NetworkProbe {
  @override
  Future<bool> isPortOpen({required String host, required int port, required Duration timeout}) async
      => host == '192.168.1.77';

  @override
  Future<bool> probeHttp({required String host, required ServiceSignature signature, required Duration timeout}) async
      => host == '192.168.1.77';

  @override
  Future<List<String>> localIpv4Addresses() async => ['192.168.1.16'];
}

final finder = ServiceFinder(signature: signature, probe: FakeProbe());
```

## Logging

`onLog` receives **one summary line per run**, not one per candidate — a /24
sweep would otherwise push 254 entries into your log sink.

```dart
ServiceFinder(signature: signature, onLog: (m) => log.info(m));
// -> "Service found at 192.168.1.77:8000 (31 probed, 812ms)"
```
