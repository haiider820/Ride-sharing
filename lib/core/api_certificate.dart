import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// The CO-Ride API's self-signed certificate (public data, safe to ship).
///
/// dart:io does not use the Android network-security-config trust anchors,
/// so pinning happens here: the HTTP client accepts a certificate only if it
/// is byte-for-byte this one. Every other host still goes through normal
/// system-CA verification.
const apiCertificatePem = '''
-----BEGIN CERTIFICATE-----
MIIDPzCCAiegAwIBAgIUYu6JZ1oqIINRcchBTDImlsDfcZowDQYJKoZIhvcNAQEL
BQAwGTEXMBUGA1UEAwwOMTcyLjEwNC4xNzAuNTYwHhcNMjYxMjEwMDgwNTAyWhcN
MzYxMjA3MDgwNTAyWjAZMRcwFQYDVQQDDA4xNzIuMTA0LjE3MC41NjCCASIwDQYJ
KoZIhvcNAQEBBQADggEPADCCAQoCggEBAJoWXHOftOLX7WKmmlau9Mfr+JWw6OXX
C/nChwKX4EogFX2KD3bIZCS6qDeu8meqPB62Ynh+DjibvKwri6oL0+BFxw7r1a2j
1yKGZKNoCdk6viY5kMRgt64pUcWow87LdV0pEy3a59rl5D9S0zSIaHjpx1pkYbH7
+kdHEaDDlnEXIuuHpV53JYOiLMhy1peabfQ+Lo28QP+DTy5SkME6dH1DvhhQyZ84
ylSl+K6Ja7OBDPdQ+fTBkzLf8GE8Jg3zan8aNZJlY9fpoQJcSxLTaLBWLj0yNhRz
RlxYG+QNhj6iOEXNOZIk/WxlThPOA09TzuPO5yU86s7NMAUoQAnEmp0CAwEAAaN/
MH0wHQYDVR0OBBYEFDKzyu725O4/4ngm2uvJoX3s+5ycMB8GA1UdIwQYMBaAFDKz
yu725O4/4ngm2uvJoX3s+5ycMBoGA1UdEQQTMBGHBKxoqjiCCWxvY2FsaG9zdDAP
BgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwICpDANBgkqhkiG9w0BAQsFAAOC
AQEAZmV/LjhbaFDAf2udQCSFpJfuVzkgtCNeYB61FswIAWaxSsSCTS2BK/lEy/RI
y3cJ17hb4MSrKJGdPa8VBN8ZEHMh82Tv2dUud4E/J7QDmZuszus327ARnHHZbT+f
lyU4Mj6e6tGpKUpiPqRWjWTE8eypRB8JWCdaoVdyAhE1Fu7h+eIq+J2eMrY0uxl2
72QYom9Z0Ceb1J8LVmD9PtKIshVFcTrzRrNujR7fcxI3Dql/PcDtCDzF+OiL4+vZ
xfiSFyqN0UoiuCMnEhw1uv84TzQWQOPaXhJKEdDQFQyesO+RMHRBBbHaJQqpv4aI
owt3VH0zVGFh85LjrgdXZL3wyQ==
-----END CERTIFICATE-----
''';

/// An HTTP client that pins the CO-Ride API certificate.
http.Client pinnedHttpClient() => IOClient(pinnedIoHttpClient());

/// The raw `dart:io` client with the same pinning, for the WebSocket
/// channel (which does not go through package:http).
HttpClient pinnedIoHttpClient() {
  final client = HttpClient();
  client.badCertificateCallback = (cert, host, port) {
    // Only the exact pinned certificate is accepted; everything else
    // keeps the normal system-CA verification.
    return cert.pem.trim() == apiCertificatePem.trim();
  };
  return client;
}