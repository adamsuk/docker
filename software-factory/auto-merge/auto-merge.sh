#!/usr/bin/env bash
# Standing auto-approve + merge for factory PRs, as adamsuk (approved by adamsuk 2026-12-13,
# no end date; stop with `systemctl --user disable --now factory-auto-merge`).
#
# A PR is approved and squash-merged only when ALL of these hold on its current head sha:
#  - author software-factory-line[bot], not a draft, no factory:blocked label;
#  - checks green: at least one check run, every one completed success/skipped/neutral;
#  - independent review done and marked: the bot's LATEST `factory:independent-review`
#    comment says PASS (an ESCALATE/FIX after a PASS blocks it) and is for this exact sha,
#    OR for an earlier sha R in the head's history where the PR's change outside CHANGELOG.md
#    is identical at R and at head (only main merged in, conflicts only in CHANGELOG.md).
#    Approved by adamsuk 2026-12-14; compared as base...R vs base...head patches, file by file,
#    with hunk line numbers ignored; a file GitHub gives no patch for (binary/huge) fails it;
#  - no outstanding actions: zero unresolved review threads, and no reviewer's latest
#    review is CHANGES_REQUESTED.
# BEHIND branches are updated as the bot. DIRTY bot branches (reviewed or not) get main merged in
# as the bot by stopgaps/merge-main.sh, which resolves CHANGELOG.md conflicts only and gives up on
# any other conflict (that head is then left alone until it changes).
# Dependabot (approved by adamsuk 2026-12-14): its PRs are merged the same way when every check is
# green, there are no open threads or change requests, no factory:blocked label, and the update is
# minor/patch only: a "minor-and-patch" group, an action pinned by sha moving to another sha, or
# "from X to Y" with the same major version (same minor too while the major is 0). Majors stay manual.
# Priority: each line `owner/repo#N` in $PRIORITY_FILE holds every other merge (bot and Dependabot)
# in that repo while that PR is open, so it isn't re-conflicted before it's reviewed and merged.
# Conflict resolution and branch updates still run. A merged or closed PR's line is ignored.
# One merge per repo per pass. DRY_RUN=1 prints decisions without acting. ONCE=1 does one pass.
set -uo pipefail
SF=${SF:-/home/mypc/Documents/repos/software-factory}
E=${E:-/home/mypc/Documents/repos/docker/software-factory/.env}
REPOS=${REPOS:-"adamsuk/software-factory adamsuk/line adamsuk/viva adamsuk/gh-factory adamsuk/activity-feed adamsuk/adamsuk adamsuk/viva-skills adamsuk/tessel adamsuk/cue"}
INTERVAL=${INTERVAL:-300}
v(){ sed -n "s/^$1=//p" "$E" | tail -n1; }
me(){ env -u GH_TOKEN -u GITHUB_TOKEN gh "$@"; }
tok(){ (cd "$SF" && FACTORY_GH_APP_ID=$(v FACTORY_GH_APP_ID) FACTORY_GH_APP_INSTALLATION_ID=$(v FACTORY_GH_APP_INSTALLATION_ID) FACTORY_GH_APP_KEY_FILE=$(v FACTORY_GH_APP_KEY_HOST_FILE) bash scripts/gh-app-token.sh); }
bot(){ GH_TOKEN=$(tok) gh "$@"; }
MM=${MM:-$(cd "$(dirname "$0")/../stopgaps" && pwd)/merge-main.sh}
SKIP=${SKIP:-$HOME/.cache/factory-auto-merge}; mkdir -p "$SKIP"
PRIORITY_FILE=${PRIORITY_FILE:-$HOME/.config/factory-auto-merge/priority}
hold_for(){ # repo -> prints the open priority PR number in repo, if any
  local line n
  [[ -f $PRIORITY_FILE ]] || return 0
  while read -r line; do
    [[ $line == "$1#"* ]] || continue
    n=${line#*#}
    [[ $(me pr view "$n" -R "$1" --json state --jq .state 2>/dev/null) == OPEN ]] && { echo "$n"; return 0; }
  done < "$PRIORITY_FILE"
}
log(){ echo "$(date +%FT%T) $*"; }
act(){ if [[ ${DRY_RUN:-0} == 1 ]]; then log "DRY $*"; return 1; fi; return 0; }

# Patches of the PR's change vs its merge base, minus CHANGELOG.md, hunk headers normalised.
pr_change(){ # repo base sha
  me api "repos/$1/compare/$2...$3" --jq '[.files[]|select(.filename!="CHANGELOG.md")|{filename,status,patch:(if .patch==null then "NOPATCH-\(.sha)" else (.patch|gsub("@@ [^@]* @@";"@@")) end)}]|sort_by(.filename)'
}
same_change(){ # repo base reviewed head -> 0 if reviewed is an ancestor and the non-CHANGELOG change is identical
  local a b st
  st=$(me api "repos/$1/compare/$3...$4" --jq '"\(.status) \(.behind_by)"') || return 1
  [[ $st == "ahead 0" ]] || return 1
  a=$(pr_change "$1" "$2" "$3") && b=$(pr_change "$1" "$2" "$4") || return 1
  [[ -n $a && $a != "[]" && $a == "$b" && $a != *NOPATCH-* ]]
}

minor_only(){ # title -> 0 if a minor/patch-only Dependabot update
  local t=$1 a b
  [[ $t == *"minor-and-patch group"* ]] && return 0
  [[ $t =~ from\ ([^ ]+)\ to\ ([^ ]+) ]] || return 1
  a=${BASH_REMATCH[1]#v}; b=${BASH_REMATCH[2]#v}
  [[ $a =~ ^[0-9a-f]{40}$ && $b =~ ^[0-9a-f]{40}$ ]] && return 0
  [[ $a =~ ^([0-9]+)\.([0-9]+) && ${BASH_REMATCH[1]} == $(cut -d. -f1 <<<"$b") ]] || return 1
  [[ ${BASH_REMATCH[1]} != 0 || ${BASH_REMATCH[2]} == $(cut -d. -f2 <<<"$b") ]]
}

merge_pr(){ # repo n sha why -> 0 if merged
  if [[ -n ${HOLD:-} && $HOLD != "$2" ]]; then log "hold $1#$2: waiting for priority $1#$HOLD"; return 1; fi
  act "merge $1#$2 ${3:0:7}" || return 1
  log "MERGING $1#$2 ${3:0:7}"
  me api -X POST "repos/$1/pulls/$2/reviews" -f commit_id="$3" -f event=APPROVE -f body="Auto-approved: $4" --jq .state 2>&1
  local r; r=$(me api -X PUT "repos/$1/pulls/$2/merge" -f merge_method=squash -f sha="$3" --jq .merged 2>&1)
  if [[ $r == true ]]; then log "MERGED $1#$2"; return 0; fi
  log "merge refused $1#$2: ${r:0:160}"; return 1
}

check_pr(){ # repo n sha base -> 0 if mergeable now
  local repo=$1 n=$2 sha=$3 base=$4 owner=${1%/*} name=${1#*/} last cr bad total q open cr_req
  last=$(me api "repos/$repo/issues/$n/comments?per_page=100" --paginate --jq '.[]|select(.user.login=="software-factory-line[bot]")|select(.body|startswith("<!-- factory:independent-review"))|.body|split("\n")[0:3]|join(" ")' | tail -n1)
  [[ -n $last ]] || { log "skip $repo#$n: no independent review"; return 1; }
  [[ $last =~ \*\*Independent\ review[^*]*:\ PASS\*\* ]] || { log "skip $repo#$n: latest independent review is not PASS"; return 1; }
  if [[ $last != *"sha=$sha"* ]]; then
    [[ $last =~ sha=([0-9a-f]{40}) ]] || { log "skip $repo#$n: review comment has no sha"; return 1; }
    same_change "$repo" "$base" "${BASH_REMATCH[1]}" "$sha" || { log "skip $repo#$n: no independent review on ${sha:0:7} (PASS on ${BASH_REMATCH[1]:0:7}, change differs)"; return 1; }
    log "carry $repo#$n: PASS on ${BASH_REMATCH[1]:0:7} holds for ${sha:0:7} (only CHANGELOG.md and main changed)"
  fi
  gates "$repo" "$n" "$sha"
}

gates(){ # repo n sha -> 0 if checks green and nothing outstanding
  local repo=$1 n=$2 sha=$3 owner=${1%/*} name=${1#*/} cr bad total q open cr_req
  cr=$(me api "repos/$repo/commits/$sha/check-runs?per_page=100")
  bad=$(jq '[.check_runs[]|select(.status!="completed" or (.conclusion|IN("success","skipped","neutral")|not))]|length' <<<"$cr")
  total=$(jq .total_count <<<"$cr")
  [[ $total -gt 0 && $bad -eq 0 ]] || { log "skip $repo#$n: checks not green ($bad of $total)"; return 1; }
  q="query{repository(owner:\"$owner\",name:\"$name\"){pullRequest(number:$n){reviewThreads(first:100){nodes{isResolved}} latestOpinionatedReviews(first:50){nodes{state}}}}}"
  read -r open cr_req < <(me api graphql -f query="$q" --jq '.data.repository.pullRequest|"\([.reviewThreads.nodes[]|select(.isResolved|not)]|length) \([.latestOpinionatedReviews.nodes[]|select(.state=="CHANGES_REQUESTED")]|length)"')
  [[ $open -eq 0 ]] || { log "skip $repo#$n: $open unresolved thread(s)"; return 1; }
  [[ $cr_req -eq 0 ]] || { log "skip $repo#$n: changes requested"; return 1; }
  return 0
}

while :; do
  for repo in $REPOS; do
    merged=0; HOLD=$(hold_for "$repo")
    while read -r n sha st base; do
      [[ -n $n ]] || continue
      # Conflicts block the factory's own review too, so resolve CHANGELOG-only conflicts on
      # every bot PR, reviewed or not (merge-main.sh refuses any other conflict).
      [[ $st == DIRTY ]] || check_pr "$repo" "$n" "$sha" "$base" || continue
      if [[ $st == DIRTY ]]; then
        [[ -e $SKIP/${repo//\//_}-$n-$sha ]] && continue
        act "resolve $repo#$n" || continue
        r=$(GH_TOKEN=$(tok) bash "$MM" "$repo" "$n" 2>&1 | grep -v ghs_ | tail -n1)
        log "RESOLVE $repo#$n ${sha:0:7}: $r"
        [[ $r == pushed* ]] || touch "$SKIP/${repo//\//_}-$n-$sha"
        continue
      fi
      if [[ $st == BEHIND ]]; then
        act "update $repo#$n" && { log "UPDATE $repo#$n ${sha:0:7}"; bot api -X PUT "repos/$repo/pulls/$n/update-branch" -f expected_head_sha="$sha" --jq .message 2>&1 | grep -v ghs_; }
        continue
      fi
      merge_pr "$repo" "$n" "$sha" "independent review PASS, all checks green, no open threads or change requests." && { merged=1; break; }
    done < <(me pr list -R "$repo" --author app/software-factory-line --json number,headRefOid,mergeStateStatus,isDraft,labels,baseRefName --jq '.[]|select(.isDraft|not)|select([.labels[].name]|index("factory:blocked")|not)|select(.mergeStateStatus|IN("CLEAN","BLOCKED","HAS_HOOKS","BEHIND","UNSTABLE","DIRTY"))|"\(.number) \(.headRefOid) \(.mergeStateStatus) \(.baseRefName)"')
    (( merged )) && continue
    while IFS=$'\t' read -r n sha st title; do
      [[ -n $n ]] || continue
      minor_only "$title" || continue
      gates "$repo" "$n" "$sha" || continue
      if [[ $st == BEHIND ]]; then
        act "update $repo#$n" && { log "UPDATE $repo#$n ${sha:0:7} (dependabot)"; bot api -X PUT "repos/$repo/pulls/$n/update-branch" -f expected_head_sha="$sha" --jq .message 2>&1 | grep -v ghs_; }
        continue
      fi
      merge_pr "$repo" "$n" "$sha" "Dependabot minor/patch update, all checks green, no open threads or change requests." && break
    done < <(me pr list -R "$repo" --author app/dependabot --json number,headRefOid,mergeStateStatus,isDraft,labels,title --jq '.[]|select(.isDraft|not)|select([.labels[].name]|index("factory:blocked")|not)|select(.mergeStateStatus|IN("CLEAN","BLOCKED","HAS_HOOKS","BEHIND","UNSTABLE"))|[.number,.headRefOid,.mergeStateStatus,.title]|@tsv')
  done
  [[ ${ONCE:-0} == 1 ]] && break
  sleep "$INTERVAL"
done
