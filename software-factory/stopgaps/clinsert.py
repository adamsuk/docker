#!/usr/bin/env python3
"""clinsert.py BASE BRANCH MAIN OUT: insert the blocks BRANCH added to BASE into MAIN.
A block starting with '## ' (a new dated section) goes above MAIN's first '## ' that is not
'## [Unreleased]' (so below an Unreleased block, where release tooling collects entries).
Other blocks go before the same following line (anchor) in MAIN. Refuses if the
branch changed or removed existing lines, or an anchor is missing/ambiguous."""
import sys, difflib
base, br, main = (open(p).read().splitlines() for p in sys.argv[1:4])
out = list(main)
blocks = []
for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(a=base, b=br, autojunk=False).get_opcodes():
    if tag in ('replace', 'delete') and any(l.strip() for l in base[i1:i2]):
        sys.exit("branch changes existing lines")
    if tag in ('insert', 'replace'):
        blocks.append((base[i1] if i1 < len(base) else None, br[j1:j2]))
if not blocks: sys.exit("nothing added")
for anchor, lines in reversed(blocks):
    first = next((k for k, l in enumerate(lines) if l.strip()), None)
    if first is None: continue
    if lines[first].startswith('## '):
        pos = next((i for i, l in enumerate(out) if l.startswith('## ') and not l.startswith('## [Unreleased]')), len(out))
        blk = lines[first:]
        while blk and not blk[-1].strip(): blk.pop()
        out[pos:pos] = blk + ['']
    else:
        hits = [i for i, l in enumerate(out) if l == anchor] if anchor is not None else [len(out)]
        if len(hits) != 1: sys.exit(f"anchor not unique in main: {anchor!r}")
        out[hits[0]:hits[0]] = lines
open(sys.argv[4], 'w').write('\n'.join(out) + '\n')
