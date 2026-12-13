#!/usr/bin/env bash
# merge-main.sh owner/repo PR : merge base into the PR branch as the bot; CHANGELOG.md
# conflicts are resolved by clinsert.py, any other conflict aborts.
set -euo pipefail
repo=$1 n=$2 T=$(dirname "$(readlink -f "$0")")
W=${WORK:-$HOME/.cache/factory-stopgaps}/wt/${repo//\//_}
read -r head base < <(gh pr view "$n" -R "$repo" --json headRefName,baseRefName --jq '"\(.headRefName) \(.baseRefName)"')
mkdir -p "$(dirname "$W")"; [[ -d $W/.git ]] || git clone -q "https://github.com/$repo.git" "$W"
cd "$W"
git -c credential.helper= -c "credential.helper=!gh auth git-credential" fetch -q origin "$base" "$head"
git checkout -q -B "$head" "origin/$head"
git -c user.name="software-factory-line[bot]" -c user.email="350985944+software-factory-line[bot]@users.noreply.github.com" merge -q --no-edit "origin/$base" >/dev/null 2>&1 && { echo "clean merge"; } || {
  conf=$(git diff --name-only --diff-filter=U)
  if [[ $conf != CHANGELOG.md ]]; then git merge --abort; echo "SKIP: conflicts in $(echo $conf | tr '\n' ' ')"; exit 3; fi
  mb=$(git merge-base HEAD "origin/$base")
  git show "$mb:CHANGELOG.md" > $W.cl.base
  git show "HEAD:CHANGELOG.md" > $W.cl.br
  git show "origin/$base:CHANGELOG.md" > $W.cl.main
  if ! python3 -I "$T/clinsert.py" $W.cl.{base,br,main} CHANGELOG.md; then git merge --abort; echo "SKIP: clinsert refused"; exit 4; fi
  grep -q '^<<<<<<<\|^>>>>>>>' CHANGELOG.md && { git merge --abort; echo "SKIP: markers"; exit 5; }
  python3 -I "$T/fixtop.py" CHANGELOG.md "$(TZ=Europe/London date +%F)" || true
  git add CHANGELOG.md
  git -c user.name="software-factory-line[bot]" -c user.email="350985944+software-factory-line[bot]@users.noreply.github.com" commit -q --no-edit
  echo "merged; CHANGELOG resolved"; git diff "origin/$base" -- CHANGELOG.md | grep '^[+-][^+-]' | head -8
}
[[ ${NOPUSH:-0} == 1 ]] && { echo "NOPUSH"; exit 0; }
git -c credential.helper= -c "credential.helper=!gh auth git-credential" push -q origin "HEAD:$head"
echo "pushed $(git rev-parse --short HEAD)"
