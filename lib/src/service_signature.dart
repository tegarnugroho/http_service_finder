/// Decides whether an HTTP response came from the service you are looking for.
///
/// [statusCode] is null when the response carried no status.
/// [headers] is lower-cased header name to values.
typedef ServiceMatcher =
    bool Function(int? statusCode, Map<String, List<String>> headers);

/// What "this is my service" means. The package has no opinion - you define it.
class ServiceSignature {
  const ServiceSignature({
    required this.port,
    required this.path,
    required this.isMatch,
  });

  /// The single port every candidate is probed on.
  final int port;

  /// Path appended to `http://<host>:<port>`.
  ///
  /// **Must be side-effect free.** A sweep sends this request to every host on
  /// the subnet, so it has to be a plain GET that only reports health or
  /// identity. Never point it at a pairing, registration, login or
  /// transaction-allocating endpoint: the first stranger that answers would
  /// receive it.
  final String path;

  /// An open port is never enough - see [defaultNonHtmlOkMatcher] for the
  /// weakest rule worth using, and prefer parsing something the service alone
  /// would return.
  final ServiceMatcher isMatch;
}

/// 2xx AND not `text/html`.
///
/// The HTML exclusion matters: a catch-all web server or a captive portal
/// answers every path with a 200 landing page, so status alone would accept any
/// of them. This is a floor, not a good matcher - if the service returns a
/// version or name field, match on that instead.
bool defaultNonHtmlOkMatcher(
  int? statusCode,
  Map<String, List<String>> headers,
) {
  if (statusCode == null || statusCode < 200 || statusCode >= 300) return false;

  final contentType = headers['content-type']?.join(',').toLowerCase() ?? '';
  return !contentType.contains('text/html');
}
