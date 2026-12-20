#!/usr/bin/env python3
"""Exercise the production mobile-print probe against a loopback IPP fixture."""

import io
import os
import shutil
import struct
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QUEUE = "/printers/Fixture"
GET_ATTRIBUTES, VALIDATE_JOB = 0x000B, 0x0004
FORMATS = (b"image/urf", b"image/pwg-raster", b"application/pdf")
EXPECTED = [(GET_ATTRIBUTES, None), *((VALIDATE_JOB, fmt) for fmt in FORMATS)]
REQUIRED_ATTRIBUTES = {
    b"printer-is-accepting-jobs", b"document-format-supported",
    b"urf-supported", b"pwg-raster-document-type-supported",
}


def attribute(tag, name, *values):
    result = bytearray()
    for value in values:
        result += struct.pack("!BH", tag, len(name)) + name
        result += struct.pack("!H", len(value)) + value
        name = b""
    return result


# Parse only the RFC 8010 framing used by the two read-only probe operations.
def read_request(body, uri):
    version, operation, request_id = struct.unpack("!HHI", body[:8])
    assert version == 0x0200 and request_id != 0, (version, request_id)
    assert operation in {GET_ATTRIBUTES, VALIDATE_JOB}, f"unexpected IPP operation: {operation:#x}"
    stream = io.BytesIO(body[8:])
    assert stream.read(1) == b"\x01", "missing operation-attributes group"
    values = {}
    name = None
    while (tag := stream.read(1)) != b"\x03":
        assert tag and tag[0] >= 0x10, f"unexpected attribute group or missing end tag: {tag!r}"
        length, = struct.unpack("!H", stream.read(2))
        if length:
            name = stream.read(length)
        assert name, "attribute value without a name"
        length, = struct.unpack("!H", stream.read(2))
        values.setdefault(name, []).append((tag[0], stream.read(length)))
    assert not stream.read(1), "request must not carry a document"
    assert values[b"attributes-charset"] == [(0x47, b"utf-8")], values
    assert values[b"printer-uri"] == [(0x45, uri)], values
    fmt = None
    if operation == GET_ATTRIBUTES:
        requested = {value for tag, value in values[b"requested-attributes"] if tag == 0x44}
        assert REQUIRED_ATTRIBUTES <= requested, requested
    else:
        assert values[b"ipp-attribute-fidelity"] == [(0x22, b"\x01")], values
        (tag, fmt), = values[b"document-format"]
        assert tag == 0x49 and fmt in FORMATS, (tag, fmt)
    return version, request_id, (operation, fmt)


def run_probe(path, rejected=None, accepting=True):
    received, errors = [], []

    class QueueHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"  # ipptool reuses the connection across operations.

        def do_POST(self):
            self.connection.settimeout(3)
            try:
                size = int(self.headers["Content-Length"])
                assert 0 < size <= 4096 and self.path == QUEUE, (size, self.path)
                assert self.headers.get_content_type() == "application/ipp"
                uri = f"ipp://127.0.0.1:{self.server.server_port}{QUEUE}".encode()
                version, request_id, request = read_request(self.rfile.read(size), uri)
                received.append(request)
            except (AssertionError, KeyError, TypeError, ValueError, struct.error) as error:
                errors.append(str(error))
                self.send_error(400)
                return
            operation, fmt = request
            status = 0x040A if rejected is not None and fmt == rejected else 0
            reply = bytearray(struct.pack("!HHIB", version, status, request_id, 0x01))
            reply += attribute(0x47, b"attributes-charset", b"utf-8")
            reply += attribute(0x48, b"attributes-natural-language", b"en")
            if status:
                reply += b"\x05" + attribute(0x49, b"document-format", fmt)
            if operation == GET_ATTRIBUTES:
                reply += b"\x04" + attribute(0x22, b"printer-is-accepting-jobs", bytes([accepting]))
                reply += attribute(0x49, b"document-format-supported", *FORMATS)
                reply += attribute(0x44, b"urf-supported", b"V1.4", b"W8", b"RS600")
                reply += attribute(0x44, b"pwg-raster-document-type-supported", b"sgray_8")
            reply += b"\x03"
            self.send_response(200)
            self.send_header("Content-Type", "application/ipp")
            self.send_header("Content-Length", str(len(reply)))
            self.end_headers()
            self.wfile.write(reply)

        def log_message(self, *_args):
            pass

    with HTTPServer(("127.0.0.1", 0), QueueHandler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            port = str(server.server_port)
            result = subprocess.run(
                ["bash", str(ROOT / "src/network/mobile-print-status.sh"), "127.0.0.1", "Fixture", port],
                env={**os.environ, "PATH": path, "FIXTURE_IPP_PORT": port},
                capture_output=True, text=True, timeout=40,
            )
        finally:
            server.shutdown()
            thread.join()
    expected_rc = int(rejected is not None or not accepting)
    assert not errors, errors
    assert result.returncode == expected_rc, (result, received)
    assert received and received == EXPECTED[:len(received)], received
    if expected_rc == 0:
        assert received == EXPECTED, received
    if rejected is not None:
        assert (VALIDATE_JOB, rejected) in received, received
    output = dict(line.split("=", 1) for line in result.stdout.splitlines())
    assert output == {
        "MOBILE_IPP": "FAIL" if expected_rc else "DETECTED",
        "AIRPRINT_DNS_SD": "DETECTED",
        "MOPRIA_DNS_SD": "DETECTED",
        "AIRPRINT_CLIENT_DISCOVERY": "NOT_TESTED",
        "AIRPRINT_PRINT": "NOT_TESTED",
        "MOPRIA_CLIENT_DISCOVERY": "NOT_TESTED",
        "MOPRIA_PRINT": "NOT_TESTED",
    }, output


def main():
    for tool in ("ipptool", "timeout"):
        if not shutil.which(tool):
            raise SystemExit(f"Missing {tool}; install cups-ipp-utils and coreutils on the test host")
    with tempfile.TemporaryDirectory(prefix="onecloud-mobile-ipp-") as temp:
        avahi = Path(temp) / "avahi-browse"
        avahi.write_text('''#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = -rpt ] || exit 2
case "$2" in _universal._sub._ipp._tcp|_ipp._tcp) ;; *) exit 2 ;; esac
printf '=;fixture;IPv4;Fixture;%s;local;fixture.local;127.0.0.1;%s;"rp=printers/Fixture" "pdl=application/pdf,image/urf,image/pwg-raster" "URF=V1.4,W8,RS600" "mopria-certified=1.3"\n' "$2" "$FIXTURE_IPP_PORT"
''', encoding="utf-8")
        avahi.chmod(0o700)
        path = os.pathsep.join((temp, os.environ["PATH"]))
        run_probe(path)
        print("ok - real IPP 2.0: attributes and Validate-Job for URF, PWG Raster and PDF")
        for fmt in FORMATS[:2]:
            run_probe(path, rejected=fmt)
        print("ok - rejecting URF or PWG Raster fails the production probe")
        run_probe(path, accepting=False)
        print("ok - a non-accepting queue fails the probe; mobile discovery and output stay NOT_TESTED")
    print("Mobile protocol simulation passed; no job was created or document sent.")


if __name__ == "__main__":
    main()
