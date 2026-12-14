#!/usr/bin/env bash
# file-tickets.sh SPEC.py OWNER/REPO : create labels, one epic per phase and its sub-issues.
# Run with the bot's GH_TOKEN exported. DRY_RUN=1 prints what it would do.
set -euo pipefail
spec=$1 repo=$2
python3 -I - "$spec" "$repo" <<'PY'
import json, subprocess, sys, os
ns = {}; exec(open(sys.argv[1]).read(), ns); repo = sys.argv[2]; dry = os.environ.get("DRY_RUN") == "1"
def gh(*a, inp=None):
    if dry: print("DRY gh", *a[:4]); return "0"
    return subprocess.run(["gh", *a], input=inp, text=True, capture_output=True, check=True).stdout.strip()
labels = {f"phase-{p}": "c5def5" for p, *_ in ns["PHASES"]}
labels.update({"epic": "3e4b9e", "maintainer": "d93f0b", "gated": "bfdadc"})
for name, color in labels.items():
    try: gh("label", "create", name, "-R", repo, "--color", color, "--force")
    except subprocess.CalledProcessError as e: print("label", name, e.stderr.strip()[:120])
for p, name, when, gate in ns["PHASES"]:
    items = [t for t in ns["TICKETS"] if t[0] == p]
    body = (f"**When:** {when}\n\n**Exit gate:** {gate}\n\nFrom [docs/phased-approach.md](../blob/main/docs/phased-approach.md). "
            "Sub-issues below: `maintainer` ones need a person; `gated` ones wait for the previous phase's exit gate, "
            "then the maintainer moves them to `factory:triage`. Review the risk table in the doc at the gate.")
    ep = gh("issue", "create", "-R", repo, "--title", f"Phase {p} · {name}", "--label", "epic", "--label", f"phase-{p}", "--body", body).rsplit("/", 1)[-1]
    print(f"epic #{ep} Phase {p}")
    for _, kind, title, tbody, size in items:
        if tbody is None:
            tbody = f"Check the Phase {p} exit gate: {gate}\n\nRecord the evidence here, then close this issue and say whether the next phase starts."
        labs = [f"phase-{p}"]
        if kind == "maintainer":
            labs.append("maintainer"); tbody = "Part of #" + ep + ". Needs a person; the factory does not pick this up.\n\n" + tbody
        elif kind == "gated":
            labs += ["factory", "gated"]
            tbody = (f"Part of #{ep}. **Gated:** waits for the Phase {p-1} exit gate. When it passes, the maintainer moves this to "
                     f"`factory:triage`, and triage writes the done-checks.\n\n**Goal (from the plan):** {tbody}\n\nTarget repo: {repo}\nSize: {size}")
        else:
            labs += ["factory", "factory:triage"]
            tbody = f"Part of #{ep}.\n\n{tbody}\n\nTarget repo: {repo}\nSize: {size}"
        args = ["issue", "create", "-R", repo, "--title", title, "--body", tbody]
        for l in labs: args += ["--label", l]
        n = gh(*args).rsplit("/", 1)[-1]
        if not dry:
            iid = gh("api", f"repos/{repo}/issues/{n}", "--jq", ".id")
            gh("api", "-X", "POST", f"repos/{repo}/issues/{ep}/sub_issues", "-F", f"sub_issue_id={iid}")
        print(f"  #{n} [{kind}] {title}")
PY
