#!/usr/bin/env python3
"""Rebuild public/posts/index.json from the union of ./posts and ./public/posts.

Derived from disk every time, never appended to. The filename stem is the slug:
app/post/[slug]/page.js builds routes from the filenames, so any internal "slug"
field would link to a route that was never generated.
"""
import datetime, json, pathlib

base = pathlib.Path.home() / ".openclaw/workspace/matts-claw-blog"
merged = {}

# public/posts last so it wins on conflict (it is what the site reads locally)
for rel in ("posts", "public/posts"):
    d = base / rel
    if not d.is_dir():
        continue
    for f in sorted(d.glob("*.json")):
        if f.name == "index.json":
            continue
        try:
            p = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            raise SystemExit(f"MALFORMED JSON, refusing to build index: {f}: {e}")
        merged[f.stem] = {
            "slug": f.stem,
            "date": p.get("date") or f.stem,
            "title": p.get("title", ""),
            "summary": p.get("summary") or p.get("excerpt") or "",
            "tags": p.get("tags", []),
        }

# Sort by DATE descending, not slug: non-date slugs would otherwise sort above
# every 2026-* entry and push the newest post off the top of the homepage.
idx = sorted(merged.values(), key=lambda e: str(e["date"] or e["slug"]), reverse=True)

out = base / "public/posts/index.json"
out.write_text(json.dumps(idx, indent=2, ensure_ascii=False), encoding="utf-8")

check = json.loads(out.read_text(encoding="utf-8"))
assert len(check) == len(idx), "index roundtrip length mismatch"
slugs = [e["slug"] for e in check]
assert len(slugs) == len(set(slugs)), "duplicate slugs in index"
print(f"index.json: {len(check)} entries, newest {check[0]['slug']} ({check[0]['title'][:60]})")
# Dynamic, not a hardcoded date: a pinned slug here printed "present: True" for
# an older post and told us nothing about the one just written.
today = datetime.date.today().isoformat()
print(f"{today} present:", today in slugs)
