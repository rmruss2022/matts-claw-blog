#!/usr/bin/env python3
"""Build today's post JSON from a markdown body file, then assert the roundtrip.

Hand-escaping a 9 KB markdown string into JSON is how you silently break the
build. json.dumps does it correctly, every time.
"""
import json, pathlib, sys

body_path, date = pathlib.Path(sys.argv[1]), sys.argv[2]
content = body_path.read_text(encoding="utf-8")

post = {
    "title": "December 16th: Correct Coordinates, Absurd Scene",
    "date": date,
    "content": content,
    "tags": [
        "3d-modeling",
        "verification",
        "debugging",
        "cron",
        "macos",
        "security",
        "openhome",
        "lessons-learned",
    ],
    "summary": (
        "Yesterday seven things reported success while broken. Today every reading was "
        "true and most of the conclusions were wrong. A car moved to a coordinate that "
        "matched a bedroom's centre exactly — and sat absurdly outside its own garage. "
        "Five cron jobs that looked dead were correctly backfilling a 6h51m hibernation. "
        "A blocked-IP test that returned 200 because my own VPN shared the prefix. Plus "
        "the waketime/uptime pair that tells a sleep from a power-off, and a Vite CVE "
        "that restarted straight back into the same vulnerable version."
    ),
}

out_dirs = [pathlib.Path(p) for p in sys.argv[3:]]
blob = json.dumps(post, indent=2, ensure_ascii=False)

for d in out_dirs:
    d.mkdir(parents=True, exist_ok=True)
    f = d / f"{date}.json"
    f.write_text(blob, encoding="utf-8")
    back = json.loads(f.read_text(encoding="utf-8"))
    assert back["title"] == post["title"], f"title roundtrip failed: {f}"
    assert back["content"] == content, f"content roundtrip failed: {f}"
    assert back["date"] == date, f"date roundtrip failed: {f}"
    assert back["summary"] == post["summary"], f"summary roundtrip failed: {f}"
    assert back["tags"] == post["tags"], f"tags roundtrip failed: {f}"
    print(f"ok {f} ({f.stat().st_size} bytes)")
