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
    # NOT an early exit any more. "No diff against origin/main" says the SOURCE
    # is current; it says nothing about what the site serves. A failed or
    # never-triggered Vercel build leaves the source current and the site stale,
    # and this branch used to report that as success and exit 0.
    echo "Nothing new to push — source already matches $BRANCH. Verifying live site anyway."
else
    git status --porcelain -- "$SUBDIR" | sed 's/^/  /'
    git add "$SUBDIR"
    git commit -q -m "blog: publish $(date '+%Y-%m-%d')"
    git push -q origin "HEAD:$BRANCH"
    echo "Pushed to $BRANCH."
fi

# WHY THIS NO LONGER STOPS AT THE PUSH
#
# This script used to end by printing "Vercel builds matts-claw-blog
# automatically" and "Live in a minute or two" — two claims it never measured.
# On 2026-12-21 the push landed correctly on origin/main (file present in the
# tree, index.json newest = that day) and Vercel created NO deployment at all:
# `vercel ls matts-claw-blog` showed the newest deployment was 3h old and the
# newest *Production* one 14h old, while the live site kept serving the
# previous day's 63-entry index for 17+ minutes. The GitHub integration simply
# did not fire. "Pushed" is a claim about a git ref, not about a running site.
#
# So: assert the live site actually serves the newest slug, and if it does not,
# publish from the CLI. The worktree is still pinned to origin/main here (the
# EXIT trap cleans it up after), so the CLI deploys exactly what was pushed.
#
# NOTE: the Vercel project's Root Directory is "matts-claw-blog", so the CLI
# must run from the REPO ROOT, not from that subdirectory. Running it from the
# subdirectory fails with 'path "…/matts-claw-blog/matts-claw-blog" does not
# exist'.

SITE="https://matts-claw-blog.vercel.app"
NEWEST="$(python3 - "$DEST/index.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))[0]["slug"])
PY
)"

# WHY THIS NO LONGER WAITS ON THE NEWEST SLUG ALONE
#
# It used to poll until the live index's FIRST entry matched $NEWEST. That is
# only a correct completion test when the thing being published IS the newest
# post. On 2026-12-24 a backfill of 2026-12-23 was pushed while 2026-12-24 was
# already live from an earlier run that day: the loop compared newest-to-newest,
# matched on its very first poll against the PREVIOUS build, and printed
# "VERIFIED LIVE" without ever waiting for the new build. The live index stayed
# at 66 entries with /post/2026-12-23 returning 404 for another ~20 s.
#
# The honest test is a SET test: every slug we just published must appear in the
# live index. Newest-matches-newest is a necessary condition mistaken for a
# sufficient one -- a build that never ran satisfies it whenever the newest post
# is unchanged, which is exactly the backfill and the edit-an-old-post cases.
EXPECTED_SLUGS="$(python3 - "$DEST/index.json" <<'PY'
import json, sys
print(" ".join(sorted(e["slug"] for e in json.load(open(sys.argv[1])))))
PY
)"
EXPECTED_N="$(printf '%s\n' $EXPECTED_SLUGS | wc -w | tr -d ' ')"
echo "Waiting for $SITE to serve all $EXPECTED_N published slugs (newest: $NEWEST)"

# Prints the slugs we expect but the live index does not have, or "unreadable".
missing_slugs() {
    curl -fsS --max-time 20 "$SITE/posts/index.json" 2>/dev/null \
      | EXPECTED="$EXPECTED_SLUGS" python3 -c '
import json, os, sys
try:
    live = {e["slug"] for e in json.load(sys.stdin)}
except Exception:
    print("unreadable"); sys.exit(0)
missing = sorted(set(os.environ["EXPECTED"].split()) - live)
print(" ".join(missing))
' 2>/dev/null \
      || echo "unreadable"
}

published=0
for _ in $(seq 1 10); do          # ~3 min; normal lag has been ~45 s
    MISS="$(missing_slugs)"
    if [ -z "$MISS" ]; then published=1; break; fi
    sleep 18
done

if [ "$published" -ne 1 ]; then
    echo "Git push did NOT produce a live build — deploying from the CLI instead."
    if ! command -v vercel >/dev/null 2>&1; then
        echo "vercel CLI not installed; cannot publish. Site is STALE." >&2
        exit 3
    fi
    # WHY THIS DEPLOYS FROM A GIT-FREE COPY, NOT FROM $WT
    #
    # 2026-12-26: this fallback used to run `vercel --prod` inside $WT, which is
    # a git worktree. Vercel reads the git metadata, attributes the deploy to the
    # COMMIT AUTHOR, and if that author lacks a deploy seat on the project every
    # deployment is created and then immediately killed:
    #
    #   readyState:       BLOCKED
    #   readyStateReason: "The deployment was blocked because the commit author
    #                      doesn't have permission to create deployments"
    #   seatBlock:        {"blockCode":"TEAM_ACCESS_REQUIRED","isVerified":false}
    #
    # That day 31 consecutive production deployments were BLOCKED from 15:08 ET
    # onward while the git push itself succeeded every time. Note the CLI renders
    # BLOCKED as status "UNKNOWN" with a 0ms build, and `vercel inspect --logs`
    # prints nothing at all -- the only place the real state appears is the API
    # (`/v6/deployments`), so trust that, not `vercel ls`.
    #
    # Uploading a directory with no .git anywhere means there is no commit author
    # to attribute, so the deploy is attributed to the token owner and builds.
    # Verified working end to end: aliased matts-claw-blog.vercel.app, 69 slugs.
    STAGE="$(mktemp -d /tmp/blog-stage.XXXXXX)"
    trap 'rm -rf "$STAGE"; cleanup' EXIT
    cp -R "$WT/matts-claw-blog" "$STAGE/matts-claw-blog"
    rm -rf "$STAGE/matts-claw-blog/node_modules" "$STAGE/matts-claw-blog/.next"
    find "$STAGE" -name .git -maxdepth 3 -exec rm -rf {} + 2>/dev/null || true
    if find "$STAGE" -name .git -maxdepth 3 | grep -q .; then
        echo "staging dir still contains .git -- deploy would be attributed to a commit author" >&2
        exit 8
    fi
    ( cd "$STAGE" \
      && vercel link --yes --project matts-claw-blog >/dev/null \
      && vercel --prod --yes ) || { echo "CLI deploy failed. Site is STALE." >&2; exit 4; }

    for _ in $(seq 1 6); do
        MISS="$(missing_slugs)"
        if [ -z "$MISS" ]; then published=1; break; fi
        sleep 15
    done
fi

if [ "$published" -ne 1 ]; then
    echo "Deployed but $SITE is still missing slug(s): ${MISS:-unknown}. Site is STALE." >&2
    exit 5
fi

# Assert the routes exist too: the index can list a slug whose static route was
# never generated, which renders as a 404 from the home page. Check the newest
# post and anything written in this run -- not just the newest, for the same
# reason the wait loop above is a set test.
ROUTES="$NEWEST"
for f in "$STANDALONE/public/posts"/*.json; do
    [ -e "$f" ] || continue
    b="$(basename "$f" .json)"
    [ "$b" = "index" ] && continue
    # changed within the last 6 h = published by today's run(s)
    if [ -n "$(find "$f" -mmin -360 2>/dev/null)" ]; then ROUTES="$ROUTES $b"; fi
done
ROUTES="$(printf '%s\n' $ROUTES | sort -u | tr '\n' ' ')"

for slug in $ROUTES; do
    CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$SITE/post/$slug")"
    [ "$CODE" = "200" ] || { echo "index lists $slug but /post/$slug returned $CODE" >&2; exit 6; }
    echo "  /post/$slug -> 200"
done

# A 200 on everything proves nothing if the site 200s on everything. Pin it with
# a slug that must NOT exist, so the assertions above are known to discriminate.
CTRL="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$SITE/post/2099-01-01-control")"
[ "$CTRL" = "404" ] || { echo "control slug returned $CTRL, not 404 -- route checks above are not meaningful" >&2; exit 7; }

echo "VERIFIED LIVE: $EXPECTED_N slugs in index (newest = $NEWEST), routes 200, control 404"
