#!/usr/bin/env bash
# Standing auto-approve + merge for factory PRs, as adamsuk (approved by adamsuk 2026-12-13,
# no end date; stop with `systemctl --user disable --now factory-auto-merge`).
#
# A PR is approved and squash-merged only when ALL of these hold on its current head sha:
#  - author software-factory-line[bot], not a draft, no factory:blocked label;
#  - checks green: at least one check run, every one completed success/skipped/neutral;
#  - independent review done and marked: the bot's LATEST `factory:independent-review`
#    comment is for this exact sha and says PASS (an ESCALATE/FIX after a PASS blocks it);
#  - no outstanding actions: zero unresolved review threads, and no reviewer's latest
#    review is CHANGES_REQUESTED.
# BEHIND branches are updated as the bot (the factory re-reviews the new sha before merge).
# One merge per repo per pass. DRY_RUN=1 prints decisions without acting. ONCE=1 does one pass.
set -uo pipefail
SF=${SF:-/home/mypc/Documents/repos/software-factory}
E=${E:-/home/mypc/Documents/repos/docker/software-factory/.env}
REPOS=${REPOS:-"adamsuk/software-factory adamsuk/line adamsuk/viva adamsuk/gh-factory adamsuk/activity-feed adamsuk/adamsuk adamsuk/viva-skills"}
INTERVAL=${INTERVAL:-300}
v(){ sed -n "s/^$1=//p" "$E" | tail -n1; }
me(){ env -u GH_TOKEN -u GITHUB_TOKEN gh "$@"; }
bot(){ GH_TOKEN=$(cd "$SF" && FACTORY_GH_APP_ID=$(v FACTORY_GH_APP_ID) FACTORY_GH_APP_INSTALLATION_ID=$(v FACTORY_GH_APP_INSTALLATION_ID) FACTORY_GH_APP_KEY_FILE=$(v FACTORY_GH_APP_KEY_HOST_FILE) bash scripts/gh-app-token.sh) gh "$@"; }
log(){ echo "$(date +%FT%T) $*"; }
act(){ if [[ ${DRY_RUN:-0} == 1 ]]; then log "DRY $*"; return 1; fi; return 0; }

check_pr(){ # repo n sha state -> 0 if mergeable now
  local repo=$1 n=$2 sha=$3 owner=${1%/*} name=${1#*/} last cr bad total q open cr_req
  last=$(me api "repos/$repo/issues/$n/comments?per_page=100" --paginate --jq '.[]|select(.user.login=="software-factory-line[bot]")|select(.body|startswith("<!-- factory:independent-review"))|.body|split("\n")[0:3]|join(" ")' | tail -n1)
  [[ $last == *"sha=$sha"* ]] || { log "skip $repo#$n: no independent review on ${sha:0:7}"; return 1; }
  [[ $last =~ \*\*Independent\ review[^*]*:\ PASS\*\* ]] || { log "skip $repo#$n: latest independent review is not PASS"; return 1; }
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
    while read -r n sha st; do
      [[ -n $n ]] || continue
      check_pr "$repo" "$n" "$sha" || continue
      if [[ $st == BEHIND ]]; then
        act "update $repo#$n" && { log "UPDATE $repo#$n ${sha:0:7}"; bot api -X PUT "repos/$repo/pulls/$n/update-branch" -f expected_head_sha="$sha" --jq .message 2>&1 | grep -v ghs_; }
        continue
      fi
      act "merge $repo#$n ${sha:0:7}" || continue
      log "MERGING $repo#$n ${sha:0:7}"
      me api -X POST "repos/$repo/pulls/$n/reviews" -f commit_id="$sha" -f event=APPROVE -f body="Auto-approved: independent review PASS on $sha, all checks green, no open threads or change requests." --jq .state 2>&1
      r=$(me api -X PUT "repos/$repo/pulls/$n/merge" -f merge_method=squash -f sha="$sha" --jq .merged 2>&1)
      if [[ $r == true ]]; then log "MERGED $repo#$n"; break; else log "merge refused $repo#$n: ${r:0:160}"; fi
    done < <(me pr list -R "$repo" --author app/software-factory-line --json number,headRefOid,mergeStateStatus,isDraft,labels --jq '.[]|select(.isDraft|not)|select([.labels[].name]|index("factory:blocked")|not)|select(.mergeStateStatus|IN("CLEAN","BLOCKED","HAS_HOOKS","BEHIND","UNSTABLE"))|"\(.number) \(.headRefOid) \(.mergeStateStatus)"')
  done
  [[ ${ONCE:-0} == 1 ]] && break
  sleep "$INTERVAL"
done
