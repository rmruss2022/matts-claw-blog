#!/bin/bash
# Publish new blog posts to the live site.
#
# WHY THIS GATHERS FROM THREE DIRECTORIES
#
# Vercel builds matts-claw-blog/ out of rmruss2022/MonoClaw, production branch
# main. It has never built the standalone rmruss2022/matts-claw-blog repo.
# But the 6pm cron's prompt still names the standalone repo, and writes to
# BOTH posts/ and public/posts/ inside it. Posts have therefore been scattered
# across three directories, two of which nothing deploys — Jun, Jul and
# Nov 25-29 were all written successfully and never appeared.
#
# Rather than depend on every writer agreeing where to put a file, this
# collects from all three and publishes the union. A post is published if it
# exists anywhere.
#
# The old version of this script began with
#   cd /Users/matthew/.openclaw/workspace/matts-claw-blog
# which does not exist on this machine (home is /Users/matthew_1), so `set -e`
# killed it on line one and its "✅ Blog deployed!" never printed.

set -euo pipefail

REPO="${BLOG_MONOREPO:-$HOME/MonoClaw}"
STANDALONE="${BLOG_STANDALONE:-$HOME/.openclaw/workspace/matts-claw-blog}"
SUBDIR="matts-claw-blog/public/posts"
BRANCH="main"

[ -d "$REPO/.git" ] || { echo "No git repo at $REPO — is MonoClaw cloned?" >&2; exit 1; }

cd "$REPO"

# A worktree pinned to main, so publishing never touches whatever branch the
# main clone is sitting on or disturbs in-progress work there.
WT="$(mktemp -d /tmp/blog-publish.XXXXXX)"
cleanup() { (cd "$REPO" && git worktree remove "$WT" --force) >/dev/null 2>&1 || true; rm -rf "$WT"; }
trap cleanup EXIT

git fetch -q origin "$BRANCH"
git worktree add -q --detach "$WT" "origin/$BRANCH"

DEST="$WT/$SUBDIR"
mkdir -p "$DEST"

for src in "$REPO/$SUBDIR" "$STANDALONE/public/posts" "$STANDALONE/posts"; do
    [ -d "$src" ] || continue
    for f in "$src"/*.json; do
        [ -e "$f" ] || continue
        b="$(basename "$f")"
        [ "$b" = "index.json" ] && continue      # rebuilt below, never copied
        if [ ! -f "$DEST/$b" ]; then cp "$f" "$DEST/$b"; fi
    done
done

# index.json is derived from whatever is on disk, never appended to — that is
# how it stayed at 6 entries while 37 more post files sat beside it.
python3 - "$DEST" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
idx = []
for f in sorted(d.glob('*.json')):
    if f.name == 'index.json':
        continue
    p = json.loads(f.read_text())
    idx.append({
        # THE FILENAME IS THE SLUG, always. app/post/[slug]/page.js builds its
        # routes from generateStaticParams() over these filenames, so a route
        # only exists at the stem. Nine posts carry an internal "slug" field
        # like "valentines-day-debugging-sql-love"; honouring those would link
        # the index at /post/valentines-day-... which was never built → 404.
        "slug": f.stem,
        "date": p.get("date", f.stem),
        "title": p.get("title", ""),
        "excerpt": p.get("excerpt") or p.get("summary") or "",
        "tags": p.get("tags", []),
    })
# By DATE, not slug. Sorting the strings put "valentines-day-..." above every
# 2026-* entry and the newest post vanished off the top of the home page.
idx.sort(key=lambda e: str(e["date"] or e["slug"]), reverse=True)
(d / 'index.json').write_text(json.dumps(idx, indent=2))
print(f"index.json: {len(idx)} posts, newest {idx[0]['slug'] if idx else 'none'}")
PY

cd "$WT"
if [ -z "$(git status --porcelain -- "$SUBDIR")" ]; then
    echo "Nothing new to publish — site is already current"
    exit 0
fi

git status --porcelain -- "$SUBDIR" | sed 's/^/  /'
git add "$SUBDIR"
git commit -q -m "blog: publish $(date '+%Y-%m-%d')"
git push -q origin "HEAD:$BRANCH"

echo "Pushed to $BRANCH — Vercel builds matts-claw-blog automatically."
echo "Live in a minute or two: https://matts-claw-blog.vercel.app"
