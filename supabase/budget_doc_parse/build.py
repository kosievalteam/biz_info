"""parsed jsonl -> 적재용 묶음 jsonl (표별 행, id 부여)."""
import sys, json, re, collections

src, allbiz_path, outp = sys.argv[1], sys.argv[2], sys.argv[3]
START = json.loads(sys.argv[4])  # 시작 id
import os
YEAR = int(os.environ.get('YEAR', '2026'))
PREFIX = f'all_budget/{YEAR}/'

allbiz = json.load(open(allbiz_path))  # {예산서키: {소관,...}}


def nz(s):
    return re.sub(r'\s', '', s or '')


ids = dict(START)


def nid(t):
    ids[t] += 1
    return ids[t]


units = []
for l in open(src):
    r = json.loads(l)
    if 'error' in r:
        continue
    key = PREFIX + r['file']
    for u in r['units']:
        units.append((key, u))
units.sort(key=lambda x: (x[0], x[1]['파일내순번']))

# 중복 묶음: 내용이 같은 사업
byh = collections.defaultdict(list)
for i, (k, u) in enumerate(units):
    if u['_secs']:  # 빈 문서는 서로 같아도 중복으로 묶지 않음
        byh[u['_hash']].append(i)
grp = {}
g = START['dup']
for h, lst in sorted(byh.items(), key=lambda x: min(x[1])):
    if len(lst) > 1:
        g += 1
        for i in lst:
            grp[i] = g

DOC_COLS = ['사업_id', 'year', '예산서키', '파일내순번', '대표', '중복묶음', '서식', '제목원문', '세부사업명', '소관', '소관_원문', '실국', '과팀', '재원구분', '회계', '계정',
            '분야코드', '분야', '부문코드', '부문', '프로그램코드', '프로그램', '단위사업코드', '단위사업', '세부사업코드', '신규', '계속', '완료', '예비타당성', '총사업비관리',
            '총액계상', '직접', '출자', '출연', '보조', '융자', '국고보조율', '융자율', '전전년결산', '전년본예산', '전년추경', '당년요구안', '정부안', '증감액', '증감률',
            '시행방법', '시행주체', '수혜자', '사업기간', '시작연도', '종료연도', '총사업비', '사업근거', '추진경위', '집행절차', '기대효과', '예타내용', '총사업비내용',
            '확정', '중기재정계획', '향후추진방향', '부처건의']

seen_rep = set()
out = open(outp, 'w')
batch = collections.defaultdict(list)
nb = 0
tot = collections.Counter()


def flush():
    global batch, nb
    if batch:
        out.write(json.dumps(batch, ensure_ascii=False, default=str) + '\n')
        nb += 1
    batch = collections.defaultdict(list)


def trim(v, n=20000):
    if isinstance(v, str) and len(v) > n:
        return v[:n]
    return v


for i, (key, u) in enumerate(units):
    sid = nid('doc')
    ab = allbiz.get(key, {})
    d = {c: u.get(c) for c in DOC_COLS}
    d['사업_id'] = sid
    d['year'] = YEAR
    d['예산서키'] = key
    d['중복묶음'] = grp.get(i)
    d['대표'] = (grp.get(i) is None) or (grp[i] not in seen_rep)
    if grp.get(i) is not None:
        seen_rep.add(grp[i])
    d['소관'] = ab.get('소관') or (nz(u.get('소관_원문')) or None)
    d['과팀'] = None
    if not d.get('세부사업명'):
        d['세부사업명'] = ab.get('세부사업명')
    for c in ('사업근거', '추진경위', '집행절차', '기대효과', '예타내용', '총사업비내용', '향후추진방향', '부처건의'):
        d[c] = trim(d[c])
    if d.get('증감률') is not None and abs(d['증감률']) >= 1e7:
        d['증감률'] = None
    batch['doc'].append(d)
    # 사업 구조
    l1 = nid('nae')
    l1amt = u.get('확정')
    src1 = '총괄표'
    if l1amt is None:
        tot_rows = [a for a in u['amount'] if a['구분'] == '기능별' and a['행종류'] == '합계']
        if tot_rows and tot_rows[0].get('정부안') is not None:
            l1amt, src1 = tot_rows[0]['정부안'], '기능별예산표'
    batch['naeyeok'].append({'구조_id': l1, '사업_id': sid, '상위_id': None, '레벨': 1, '순번': 1, '정렬경로': '001',
                             '사업명': d['세부사업명'], '정부안': l1amt, '금액출처': src1 if l1amt is not None else None})
    names = {}
    last2 = None
    n2 = 0
    n3 = 0
    row_node = {}
    for a in u['amount']:
        if a['구분'] != '기능별' or a['행종류'] == '합계':
            continue
        nm = a['항목명']
        if not nm:
            continue
        # 내내역(-) 행
        if a.get('_kind3'):
            pass
    nae = u.get('_nae', [])
    # amount 행과 _nae 의 순서가 같음 (기능별 내역/내내역)
    fn_rows = [a for a in u['amount'] if a['구분'] == '기능별' and a['행종류'] == '내역']
    for idx, (lvl, nm, amt) in enumerate(nae):
        if lvl == 2 or last2 is None:
            n2 += 1
            n3 = 0
            cid = nid('nae')
            last2 = cid
            batch['naeyeok'].append({'구조_id': cid, '사업_id': sid, '상위_id': l1, '레벨': 2, '순번': n2, '정렬경로': f'001.{n2:03d}',
                                     '사업명': nm, '정부안': amt, '금액출처': '기능별예산표'})
            names.setdefault(nz(nm), cid)
        else:
            n3 += 1
            cid = nid('nae')
            batch['naeyeok'].append({'구조_id': cid, '사업_id': sid, '상위_id': last2, '레벨': 3, '순번': n3, '정렬경로': f'001.{n2:03d}.{n3:03d}',
                                     '사업명': nm, '정부안': amt, '금액출처': '기능별예산표'})
        if idx < len(fn_rows):
            row_node[id(fn_rows[idx])] = cid
    names.setdefault(nz(d['세부사업명']), l1)

    def link(nm):
        z = nz(nm)
        if not z:
            return None
        if z in names:
            return names[z]
        for k2, v in names.items():
            if len(k2) >= 3 and (z.startswith(k2) or k2.startswith(z)) and len(z) >= 3:
                return v
        return None

    for a in u['amount']:
        row = {k: a.get(k) for k in ('구분', '행순번', '행종류', '항목명', '비목코드', '전전년예산', '전전년현액', '전전년집행', '전전년이월', '전전년불용',
                                     '전년예산', '전년현액', '전년집행', '정부안', '기타값')}
        row['사업_id'] = sid
        row['구조_id'] = row_node.get(id(a))
        batch['amount'].append(row)
    for n, x in enumerate(u['agency'], 1):
        batch['agency'].append({'id': nid('agency'), '사업_id': sid, '구조_id': link(x['내역사업명']), '순번': n, '내역사업명': x['내역사업명'],
                                '구분': x['구분'], '기관명': x['기관명'], '부서명': None})
    for x in u['content']:
        batch['content'].append({'id': nid('content'), '사업_id': sid, '구조_id': link(x['사업명']), '사업명': x['사업명'], '목적': trim(x['목적']), '내용': trim(x['내용'])})
    for x in u['calc']:
        batch['calc'].append({'id': nid('calc'), '사업_id': sid, '구조_id': link(x['내역사업명']), '순번': x['순번'], '내역사업명': x['내역사업명'],
                              '전년예산': x['전년예산'], '정부안': x['정부안'], '증감액': x['증감액'], '머리줄': trim(x['머리줄'], 2000),
                              '설명': trim(x['설명']), '산출근거': trim(x['산출근거']), '원문': trim(x['원문'])})
    for x in u['law']:
        batch['law'].append({'id': nid('law'), '사업_id': sid, '순번': x['순번'], '법령명': x['법령명'], '조번호': x['조번호'], '조제목': x['조제목'], '원문': trim(x['원문'], 4000)})
    for x in u['history']:
        batch['history'].append({'id': nid('history'), '사업_id': sid, '순번': x['순번'], '시점': x['시점'], '연도': x['연도'], '월': x['월'], '내용': trim(x['내용'], 4000)})
    ys = set()
    for x in u['yearly']:
        if x['연도'] in ys:
            continue
        ys.add(x['연도'])
        batch['yearly'].append({'사업_id': sid, '연도': x['연도'], '사업비': x['사업비'], '원문': x['원문']})
    for x in u['support']:
        batch['support'].append({'id': nid('support'), '사업_id': sid, '구조_id': link(x['내역사업명']), '내역사업명': x['내역사업명'], '구분': x['구분'],
                                 '기관명': x['기관명'], '지원금액': x['지원금액'], '지원비율': x['지원비율'], '법적근거': x['법적근거']})
    for x in u['perf']:
        batch['perf'].append({'지표_id': nid('perf'), '사업_id': sid, '순번': x['순번'], '지표명': x['지표명'], '단위': x['단위'], '측정산식': x['측정산식'],
                              '목표치근거': x['목표치근거'], '자료수집': x['자료수집'], '비고': x['비고'], '값': x['값'] or {}})
    for x in u['result']:
        batch['result'].append({'id': nid('result'), '사업_id': sid, '연도': x['연도'], '연도_원문': x['연도_원문'], '내용': trim(x['내용'])})
    for x in u['eval']:
        batch['eval'].append({'사업_id': sid, '구분': x['구분'], '순번': x['순번'], '평가지적명': x['평가지적명'], '연도': x['연도'],
                              '의견_지적': trim(x['의견_지적']), '결과_조치': trim(x['결과_조치']), '등급': x['등급'], '원문': trim(x['원문'])})
    sy = set()
    for x in u['settle']:
        if x['연도'] in sy:
            continue
        sy.add(x['연도'])
        batch['settle'].append({'사업_id': sid, '연도': x['연도'], '본예산': x.get('본예산'), '추경': x.get('추경'), '전년도이월': x.get('전년도이월'),
                                '이전용등': x.get('이전용등'), '예산현액': x.get('예산현액'), '집행액': x.get('집행액'), '집행률': x.get('집행률'),
                                '다음연도이월': x.get('다음연도이월'), '불용액': x.get('불용액')})
    for x in u['settle_note']:
        batch['settle_note'].append({'id': nid('settle_note'), '사업_id': sid, '연도': x['연도'], '유형': x['유형'], '금액': x['금액'], '사유': trim(x['사유'], 4000)})
    for x in u['check']:
        batch['check'].append({'id': nid('check'), '사업_id': sid, '규칙코드': x['규칙코드'], '규칙': x['규칙'], '대상': x['대상'],
                               '기대값': x['기대값'], '실제값': x['실제값'], '비고': x['비고']})
    for t, v in batch.items():
        pass
    if len(batch['doc']) >= 40:
        for t, v in batch.items():
            tot[t] += len(v)
        flush()
for t, v in batch.items():
    tot[t] += len(v)
flush()
print(json.dumps({'batches': nb, 'rows': tot, 'last_ids': ids, 'dup_groups': g - START['dup']}, ensure_ascii=False))
