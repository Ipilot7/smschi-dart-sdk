# Changelog

## 0.1.1

- Added healthCheck(), a dedicated User-Agent and Cloudflare error reporting.
- Accept versioned base URLs and poll every three seconds by default.

## 0.1.0

- Initial local Dart VM SDK for the public SMSchi API.
- Typed complete DTOs, X-API-Key authentication, bounded native HTTP transport.
- No automatic SMS write retries; opt-in deadline-bounded GET retries.
- Russian documentation, guarded example and synthetic loopback tests.
