# Security Policy

## Supported Versions

This project is pre-1.0. Only the latest commit on `main` and the most recent tagged release (currently [`v0.1.0`](CHANGELOG.md#v010--2026-12-09)) receive fixes.

## Reporting a Vulnerability

Please do NOT open a public issue for a vulnerability. Use GitHub Private Vulnerability Reporting: Repository -> Security -> Report a vulnerability.

Include: affected file/service, reproduction steps, LAN preconditions. You can expect an initial response within 7 days.

## Scope Notes

Designed for a trusted LAN only. IPP printing is unauthenticated by design on the LAN; CUPS web administration requires HTTPS + admin credentials. Do not expose printing, scanning or administration services to untrusted networks. The deployment assumes a trusted host and service environment, with physical USB access restricted to trusted operators and peripherals. VID/PID matching is not device authentication.

Redact private addresses and boot identifiers from reports before publication. The documentation check covers the current tree only; removing a value from a document does not remove it from Git history. Do not publish raw device reports or credentials.

Release provenance is recorded in the [changelog](CHANGELOG.md); a source tag or an Actions result is not an artifact signature.

Vulnerabilities in upstream CUPS, SANE, SpliX or AirSane should be reported upstream.
