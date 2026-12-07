# Security Policy

## Supported Versions

This project is pre-1.0. Only the latest commit on `main` and the most recent tagged release (currently 0.1.0-phase1) receive fixes.

## Reporting a Vulnerability

Please do NOT open a public issue for a vulnerability. Use GitHub Private Vulnerability Reporting: Repository -> Security -> Report a vulnerability.

Include: affected file/service, reproduction steps, LAN preconditions. You can expect an initial response within 7 days.

## Scope Notes

Designed for a trusted LAN only. IPP printing is unauthenticated by design on the LAN; CUPS web administration requires HTTPS + admin credentials. Vulnerabilities in upstream CUPS, SANE, SpliX or AirSane should be reported upstream.
