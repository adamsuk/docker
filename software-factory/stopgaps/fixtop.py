#!/usr/bin/env python3
"""fixtop.py CHANGELOG TODAY: if the first '## <date>' section is older than a later one,
re-date it to TODAY. If that leaves two bare '## TODAY' headings, merge the first into the
second ('### X' subsections combined). Exit 0 changed, 3 nothing to do."""
import re, sys
p, today = sys.argv[1], sys.argv[2]
lines = open(p).read().split('\n')
idx = [i for i, l in enumerate(lines) if l.startswith('## ')]
date = lambda l: (re.match(r'## (\d{4}-\d{2}-\d{2})', l) or [None, None])[1]
if len(idx) < 2 or not date(lines[idx[0]]): sys.exit(3)
d0 = date(lines[idx[0]]); rest = [date(lines[i]) for i in idx[1:] if date(lines[i])]
if d0 >= max(rest) and d0 >= max(rest + [d0]): sys.exit(3)
lines[idx[0]] = lines[idx[0]].replace(d0, today, 1)
h0 = lines[idx[0]]
dup = [i for i in idx[1:] if lines[i] == h0]
if dup:
    j = dup[0]
    first = lines[idx[0] + 1: idx[1]]            # body of re-dated section
    end = next((i for i in idx if i > j), len(lines))
    body = lines[j + 1:end]
    # merge subsections
    def subs(b):
        out, cur = {}, None; order = []
        for l in b:
            if l.startswith('### '): cur = l; order.append(l) if l not in out else None; out.setdefault(l, [])
            elif cur and l.strip(): out[cur].append(l)
        return out, order
    a, ao = subs(first); b, bo = subs(body)
    for k in ao:
        if k in b: b[k] = a[k] + b[k]
        else: b[k] = a[k]; bo.append(k)
    merged = []
    for k in bo: merged += ['', k, ''] + b[k]
    new = lines[:idx[0]] + lines[idx[1]:j] + [h0] + merged + [''] + lines[end:]
    # idx[1]..j are sections between; keep them, put merged section where the dup was
    lines = new
out = '\n'.join(lines)
out = re.sub(r'\n{3,}', '\n\n', out)
open(p, 'w').write(out)
