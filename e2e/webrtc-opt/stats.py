#!/usr/bin/env python3
# stats.py FILE.jsonl KEY1,KEY2 METRIC...: group by keys, print n, median, min, max, IQR of each metric
import json, statistics as st, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip().startswith('{')]
keys = sys.argv[2].split(','); metrics = sys.argv[3:]
groups = {}
for r in rows:
    groups.setdefault(tuple(str(r.get(k)) for k in keys), []).append(r)
def q(v, p):
    v = sorted(v); i = (len(v) - 1) * p; lo = int(i); hi = min(lo + 1, len(v) - 1)
    return v[lo] + (v[hi] - v[lo]) * (i - lo)
for g in sorted(groups):
    rs = groups[g]
    parts = []
    for m in metrics:
        v = [r[m] for r in rs if isinstance(r.get(m), (int, float))]
        if v:
            parts.append(f'{m}: med {st.median(v):.2f} [{min(v):.2f}..{max(v):.2f}] iqr {q(v, .25):.2f}-{q(v, .75):.2f} n={len(v)}')
        else:
            parts.append(f'{m}: n=0')
    bad = sum(1 for r in rs if r.get('exit', 0) != 0 or r.get('sha_ok') is False or r.get('done') is False)
    print(' '.join(g), '|', ' | '.join(parts), f'| runs={len(rs)} bad={bad}')
