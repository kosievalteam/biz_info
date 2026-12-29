"""build.py 묶음(표별 행) -> budget_doc 한 행(목록 열) 묶음."""
import sys, json, collections
COL = {'naeyeok': ('내역구조', None), 'amount': ('예산내역', None), 'agency': ('시행기관', 'id'), 'content': ('사업내용', 'id'),
       'calc': ('산출근거', 'id'), 'law': ('근거법령', 'id'), 'history': ('경위', 'id'), 'yearly': ('연도별사업비', None),
       'support': ('지원기관', 'id'), 'perf': ('성과지표', None), 'result': ('실적', 'id'), 'eval': ('평가지적', 'id'),
       'settle': ('결산', None), 'settle_note': ('결산사유', 'id'), 'check': ('확인필요', 'id')}
src, outp = sys.argv[1], sys.argv[2]
out = open(outp, 'w'); n = 0; tot = collections.Counter()
for l in open(src):
    b = json.loads(l)
    docs = {d['사업_id']: d for d in b['doc']}
    for t, rows in b.items():
        if t == 'doc': continue
        col, drop = COL[t]
        for r in rows:
            sid = r.pop('사업_id')
            if drop: r.pop(drop, None)
            r.pop('id', None) if t not in ('naeyeok', 'perf') else None
            docs[sid].setdefault(col, []).append(r); tot[col] += 1
    out.write(json.dumps(list(docs.values()), ensure_ascii=False, default=str) + '\n'); n += len(docs)
print(n, dict(tot))
