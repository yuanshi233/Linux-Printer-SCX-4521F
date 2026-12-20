#!/usr/bin/env python3
"""Check tracked Markdown's inline local links and common disclosure patterns."""

import ipaddress
import re
import subprocess
from collections import Counter
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
TRACKED = set(subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0"))
PRIVATE_RANGES = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))
LINK = re.compile(r"\[[^\]\n]*\]\(<?([^\s)>]+)>?(?:\s+\"[^\"\n]*\")?\)")
IPV4 = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])")
BOOT_ID = re.compile(r"\bboot_id[\x60 ]*[:=][\x60 ]*[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b", re.I)
SECRET = re.compile(r"BEGIN [A-Z ]*PRIVATE KEY|\b(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}|\b(?:password|passwd|api[_-]?key|secret)[\x60 ]*[:=][\x60 '\"]*[^\s\x60'\"<>]+", re.I)


def anchors(text):
    seen = set()
    for heading in re.findall(r"^#{1,6}\s+(.+?)\s*#*\s*$", text, re.M):
        slug = re.sub(r"[^\w -]", "", heading.lower()).replace(" ", "-")
        unique = slug
        suffix = 0
        while unique in seen:
            suffix += 1
            unique = f"{slug}-{suffix}"
        seen.add(unique)
    return seen


def has_private_address(line):
    for value in IPV4.findall(line):
        try:
            address = ipaddress.ip_address(value)
        except ValueError:
            continue
        if any(address in network for network in PRIVATE_RANGES):
            return True
    return False


def check_acceptance_summary(text):
    rows, summary = text.split("## Device acceptance summary", 1)
    row_states = re.findall(r"^\| [0-7]\.\d+[a-z]? \| [^|]+ \| ([A-Z_]+) \|", rows, re.M)
    counts = Counter(state for state in row_states if state != "VERIFIED")
    printed = {state: int(count) for state, count in re.findall(r"^\| ([A-Z_]+) \| (\d+) \|", summary, re.M)}
    return dict(counts) == printed and bool(counts)


def main():
    docs = {name: (ROOT / name).read_text(encoding="utf-8") for name in sorted(TRACKED) if name.endswith(".md")}
    failures = []
    for name, text in docs.items():
        fenced = False
        for number, line in enumerate(text.splitlines(), 1):
            location = f"{name}:{number}"
            if has_private_address(line) or BOOT_ID.search(line) or SECRET.search(line):
                failures.append(f"{location}: potential disclosure (value omitted)")
            if line.lstrip().startswith(("```", "~~~")):
                fenced = not fenced
                continue
            if fenced:
                continue
            for link in LINK.findall(line):
                url = urlsplit(link)
                if url.scheme or url.netloc:
                    continue
                target = (ROOT / name).parent / unquote(url.path) if url.path else ROOT / name
                if url.path.startswith("/"):
                    target = ROOT / unquote(url.path).lstrip("/")
                try:
                    target = target.resolve().relative_to(ROOT).as_posix()
                except ValueError:
                    failures.append(f"{location}: link points outside the repository")
                    continue
                if target not in TRACKED and not any(file.startswith(target + "/") for file in TRACKED):
                    failures.append(f"{location}: missing tracked target {target}")
                elif url.fragment and target in docs and unquote(url.fragment) not in anchors(docs[target]):
                    failures.append(f"{location}: missing heading in {target}")
    if not check_acceptance_summary(docs["docs/acceptance-checklist.md"]):
        failures.append("docs/acceptance-checklist.md: device acceptance summary does not match its rows")
    if failures:
        print("\n".join(failures))
        return 1
    print(f"Checked inline local links and common disclosure patterns in {len(docs)} tracked Markdown files; device acceptance totals match.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
