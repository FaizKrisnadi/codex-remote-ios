# Security Policy

## Supported Scope

This app is intended for private networks. Public internet exposure is out of scope by design.

## Reporting a Vulnerability

If you find a security issue, do not open a public issue with exploit details.

Send:

- clear impact summary
- affected file(s) and function(s)
- reproducible steps
- optional patch suggestion

Use private contact with the repository owner for disclosure.

## Security Defaults

- Bearer token auth in headers
- Query token auth disabled
- Token stored in iOS Keychain
- Optional biometric gate for write actions
- Read-only mode available for safer operation
- Local HTML preview sanitization blocks active content

## Operational Recommendations

- Run bridge on trusted hosts only
- Restrict bridge access to Tailscale/private LAN
- Rotate token after device loss, compromise, or team offboarding
- Review staged files with `./scripts/public_safe_check.sh` before push
