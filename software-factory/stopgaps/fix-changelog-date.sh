#!/usr/bin/env bash
# fix-changelog-date.sh owner/repo PR : re-date the PR's CHANGELOG top section to today (Europe/London)
# when it sits above a newer section (see fixtop.py); commit + push as the bot. NOPUSH=1 to preview.
set -euo pipefail
repo=$1 n=$2 T=$(dirname "$(readlink -f "$0")")
W=${WORK:-$HOME/.cache/factory-stopgaps}/wt/${repo//\//_}
head=$(gh pr view "$n" -R "$repo" --json headRefName --jq .headRefName)
mkdir -p "$(dirname "$W")"; [[ -d $W/.git ]] || git clone -q "https://github.com/$repo.git" "$W"
cd "$W"; git -c credential.helper= -c "credential.helper=!gh auth git-credential" fetch -q origin "$head"
git checkout -q -f -B "$head" "origin/$head"
rc=0; python3 -I "$T/fixtop.py" CHANGELOG.md "$(TZ=Europe/London date +%F)" || rc=$?
[[ $rc == 3 ]] && { echo "ok already"; exit 0; }; [[ $rc == 0 ]] || exit $rc
git diff -U0 CHANGELOG.md | grep '^[-+]##' || true
[[ ${NOPUSH:-0} == 1 ]] && { git checkout -q -- CHANGELOG.md; echo NOPUSH; exit 0; }
git add CHANGELOG.md
git -c user.name="software-factory-line[bot]" -c user.email="350985944+software-factory-line[bot]@users.noreply.github.com" commit -q -m "changelog: date this entry today so sections stay newest first"
git -c credential.helper= -c "credential.helper=!gh auth git-credential" push -q origin "HEAD:$head"
echo "pushed $(git rev-parse --short HEAD)"
