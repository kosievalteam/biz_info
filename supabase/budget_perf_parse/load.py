"""parsed.jsonl → budget_perf_doc / budget_perf_indicator 적재(일회용 적재 함수 tmp_load_budget_perf 사용).
환경변수: SUPA_URL, SUPA_KEY(publishable), LOAD_TOKEN_FILE"""
import json, os, re, sys, urllib.request
src = sys.argv[1]
URL, K = os.environ['SUPA_URL'], os.environ['SUPA_KEY']
tok = open(os.environ['LOAD_TOKEN_FILE']).read().strip()
R = [json.loads(l) for l in open(src)]
docs, inds = [], []
for r in R:
    key = r['key']; y = int(key.split('/')[1])
    ii = [x for x in r['지표'] if not re.search(r'성과계획서', x['원지표명'])]
    for n, x in enumerate(ii, 1):
        name, unit = x['지표명'], x['단위'] or ''
        m = re.fullmatch(r'[\(（]\s*단위\s*[:：]?\s*([^)）]*)[\)）]', name or '')
        if m:
            name, unit = '', unit or m.group(1).strip()
        inds.append({'예산서키': key, 'year': y, '순번': n, '지표명': name or '(지표명 없음)', '단위': unit,
                     '원지표명': x['원지표명'], '형식': x['형식'], '가중치': x.get('가중치', ''), '성과분야': x.get('성과분야', ''),
                     '목표치근거': x['목표치근거'], '측정산식': x['측정산식'], '자료수집': x['자료수집'], '값': x['값']})
    st = r['상태'] if (ii or r['상태'] != '지표있음') else '해당없음'
    docs.append({'예산서키': key, 'year': y, '상태': st,
                 '사유': r.get('사유') or None if st != '영역없음' else '사업효과 항목이 없는 서식(기금 사업설명서 등)',
                 '지표수': len(ii), '원문': r['원문']})
def post(d, i):
    body = json.dumps({'p_token': tok, 'p_docs': d, 'p_inds': i}, ensure_ascii=False).encode()
    req = urllib.request.Request(URL + '/rest/v1/rpc/tmp_load_budget_perf', data=body, method='POST',
                                 headers={'apikey': K, 'Authorization': 'Bearer ' + K, 'Content-Type': 'application/json'})
    return int(urllib.request.urlopen(req, timeout=120).read().decode())
tot = 0
for s in range(0, len(docs), 100):
    dd = docs[s:s + 100]; ks = {d['예산서키'] for d in dd}
    tot += post(dd, [x for x in inds if x['예산서키'] in ks])
print(len(docs), 'docs', tot, 'indicators')
