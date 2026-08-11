## 0.1.1

- Docs and examples only, no API or behaviour change.
- Replaced application-specific examples in the README, the example and the
  library docs with neutral ones: `127.0.0.1` and generic `192.168.1.x`
  addresses, a `/health` probe path, an `/identity` matcher path and a
  `serviceHost` config key.
- Test fixtures use the same neutral addresses.

## 0.1.0

- Initial release.
- `ServiceFinder.discover()` sweeps the local network in priority order:
  loopback, caller-supplied hosts, own interface addresses, then a /24 sweep.
- `ServiceSignature` lets the caller define what counts as a match;
  `defaultNonHtmlOkMatcher` provides the 2xx-and-not-HTML floor.
- Two-phase probing: a short TCP connect filters dead hosts before any HTTP
  request is sent.
- `NetworkProbe` seam so searches can be tested without opening a socket;
  `DartIoNetworkProbe` is the only implementation that touches the network.
- Sealed `DiscoveryResult` (`DiscoveryFound` / `DiscoveryNotFound`) carrying the
  probe count and elapsed time.
- Zero runtime dependencies.
